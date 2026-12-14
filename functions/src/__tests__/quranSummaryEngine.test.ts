import { describe, it } from "node:test";
import * as assert from "node:assert/strict";
import {
  computeSantriHafalanSummary,
  countMemorizedInSubRangeFromEncoded,
  decodeAyatRanges,
  encodeAyatRanges,
  extractRelevantSnapshot,
  getJuzMeta,
  getQuranMetadata,
  isSameRelevantSnapshot,
  isZiyadahJenis,
  mergeAyatRanges,
  type RawHafalanRecord,
} from "../quranSummaryEngine";

describe("quranSummaryEngine", () => {
  it("loads complete quran.json metadata (114 surahs, 30 juz, 6236 ayat)", () => {
    const meta = getQuranMetadata();
    assert.equal(meta.surahs.length, 114);
    assert.equal(meta.juz.length, 30);

    const totalFromSurahs = meta.surahs.reduce((sum, s) => sum + s.ayat_count, 0);
    const totalFromJuz = meta.juz.reduce((sum, j) => sum + j.total_ayat, 0);
    assert.equal(totalFromSurahs, 6236);
    assert.equal(totalFromJuz, 6236);
  });

  it("classifies jenis identically to Web Admin mapHafalanDoc", () => {
    assert.equal(isZiyadahJenis("ziyadah"), true);
    assert.equal(isZiyadahJenis("Ziyadah"), true);
    assert.equal(isZiyadahJenis("hafalan_baru"), true);
    assert.equal(isZiyadahJenis(undefined), true);
    assert.equal(isZiyadahJenis("murajaah"), false);
    assert.equal(isZiyadahJenis("Muraja'ah"), false);
    assert.equal(isZiyadahJenis("MURAJAAH"), false);
  });

  it("merges overlapping, duplicate, and adjacent ranges cleanly", () => {
    const merged = mergeAyatRanges([
      { start: 30, end: 76 },
      { start: 1, end: 50 },
      { start: 77, end: 141 },
      { start: 200, end: 210 },
      { start: 205, end: 208 },
      { start: 250, end: 245 }, // reversed
    ]);
    assert.deepEqual(merged, [
      { start: 1, end: 141 },
      { start: 200, end: 210 },
      { start: 245, end: 250 },
    ]);

    const encoded = encodeAyatRanges(merged);
    assert.equal(encoded, "1-141,200-210,245-250");
    assert.deepEqual(decodeAyatRanges(encoded), merged);
  });

  it("returns zeroed summary for empty santri and ignores Murajaah or other santri", () => {
    const records: RawHafalanRecord[] = [
      {
        santriId: "s1",
        jenis: "murajaah",
        surahId: 78,
        ayatMulai: 1,
        ayatSelesai: 40,
        tanggalSetoranMs: 1_700_000_000_000,
      },
      {
        santriId: "s2",
        jenis: "ziyadah",
        surahId: 78,
        ayatMulai: 1,
        ayatSelesai: 40,
        tanggalSetoranMs: 1_700_000_000_000,
      },
    ];

    const summary = computeSantriHafalanSummary("s1", records);
    assert.equal(summary.santriId, "s1");
    assert.equal(summary.totalMemorizedAyat, 0);
    assert.equal(summary.totalZiyadahRecords, 0);
    assert.deepEqual(summary.completedJuzList, []);
    assert.deepEqual(summary.memorizedSurahRanges, {});
    assert.equal(summary.lastSetoranMs, null);
    assert.equal(Object.keys(summary.juzProgressMap).length, 30);
    assert.equal(summary.juzProgressMap["30"], 0);
    assert.equal(summary.juzMemorizedAyatMap["30"], 0);
  });

  it("handles overlapping/adjacent Ziyadah, clamping, legacy surahNumber, and lastSetoranMs", () => {
    const records: RawHafalanRecord[] = [
      {
        santriId: "s1",
        jenis: "ziyadah",
        surahId: 78, // An-Naba (40 ayat)
        ayatMulai: 1,
        ayatSelesai: 20,
        tanggalSetoranMs: 1_700_000_000_000,
      },
      {
        santriId: "s1",
        jenis: "ziyadah",
        surahNumber: 78, // legacy field fallback
        ayatMulai: 15,
        ayatSelesai: 30,
        tanggalSetoranMs: 1_700_086_400_000,
      },
      {
        santriId: "s1",
        jenis: "ziyadah",
        surahId: 78,
        ayatMulai: 31,
        ayatSelesai: 99, // clamped to 40
        tanggalSetoranMs: 1_700_050_000_000,
      },
    ];

    const summary = computeSantriHafalanSummary("s1", records);
    const juz30 = getJuzMeta(30)!;

    assert.equal(summary.totalZiyadahRecords, 3);
    assert.equal(summary.totalMemorizedAyat, 40);
    assert.equal(summary.juzMemorizedAyatMap["30"], 40);
    assert.equal(summary.juzProgressMap["30"], 40 / juz30.total_ayat);
    assert.equal(summary.memorizedSurahRanges["78"], "1-40");
    assert.equal(summary.lastSetoranMs, 1_700_086_400_000);
    assert.deepEqual(summary.completedJuzList, []);
  });

  it("splits cross-juz surah (Al-Baqarah 1-286) accurately across Juz 1, 2, and 3", () => {
    const records: RawHafalanRecord[] = [
      {
        santriId: "s1",
        jenis: "ziyadah",
        surahId: 2, // Al-Baqarah: Juz 1 (1-141), Juz 2 (142-252), Juz 3 (253-286)
        ayatMulai: 1,
        ayatSelesai: 286,
        tanggalSetoranMs: 1_700_000_000_000,
      },
    ];

    const summary = computeSantriHafalanSummary("s1", records);
    const juz1 = getJuzMeta(1)!;
    const juz2 = getJuzMeta(2)!;
    const juz3 = getJuzMeta(3)!;

    assert.equal(summary.juzMemorizedAyatMap["1"], 141);
    assert.equal(summary.juzProgressMap["1"], 141 / juz1.total_ayat);

    assert.equal(summary.juzMemorizedAyatMap["2"], 111);
    assert.equal(juz2.total_ayat, 111);
    assert.equal(summary.juzProgressMap["2"], 1);

    assert.equal(summary.juzMemorizedAyatMap["3"], 34);
    assert.equal(summary.juzProgressMap["3"], 34 / juz3.total_ayat);

    assert.equal(summary.totalMemorizedAyat, 286);
    assert.deepEqual(summary.completedJuzList, [2]);
    assert.equal(summary.memorizedSurahRanges["2"], "1-286");
  });

  it("marks full Juz 30 (Surahs 78-114) as 100% completed", () => {
    const meta = getQuranMetadata();
    const juz30 = getJuzMeta(30)!;
    const records: RawHafalanRecord[] = juz30.surahs.map((seg, idx) => {
      const surah = meta.surahs.find((s) => s.id === seg.surah_id)!;
      return {
        santriId: "s30",
        jenis: "ziyadah",
        surahId: seg.surah_id,
        ayatMulai: 1,
        ayatSelesai: surah.ayat_count,
        tanggalSetoranMs: 1_700_000_000_000 + idx * 1000,
      };
    });

    const summary = computeSantriHafalanSummary("s30", records);
    assert.equal(summary.juzMemorizedAyatMap["30"], juz30.total_ayat);
    assert.equal(summary.juzProgressMap["30"], 1);
    assert.deepEqual(summary.completedJuzList, [30]);
    assert.equal(summary.totalMemorizedAyat, juz30.total_ayat);
    assert.equal(summary.totalZiyadahRecords, juz30.surahs.length);
  });

  it("supports exact Program Reguler fractional sub-ranges via memorizedSurahRanges", () => {
    // Ash-Shaff (Surah 61: 14 ayat) split 1-5 vs 6-14; Al-Baqarah (Surah 2) split 1-76 / 77-141 / 142-202 / 203-252
    const records: RawHafalanRecord[] = [
      { santriId: "reg1", jenis: "ziyadah", surahId: 61, ayatMulai: 1, ayatSelesai: 5 },
      { santriId: "reg1", jenis: "ziyadah", surahId: 2, ayatMulai: 1, ayatSelesai: 76 },
      { santriId: "reg1", jenis: "ziyadah", surahId: 2, ayatMulai: 142, ayatSelesai: 202 },
    ];

    const summary = computeSantriHafalanSummary("reg1", records);
    assert.equal(summary.memorizedSurahRanges["61"], "1-5");
    assert.equal(summary.memorizedSurahRanges["2"], "1-76,142-202");

    // Ash-Shaff sub-ranges
    assert.equal(countMemorizedInSubRangeFromEncoded(summary.memorizedSurahRanges, 61, 1, 5), 5);
    assert.equal(countMemorizedInSubRangeFromEncoded(summary.memorizedSurahRanges, 61, 6, 14), 0);

    // Al-Baqarah 4 sub-ranges
    assert.equal(countMemorizedInSubRangeFromEncoded(summary.memorizedSurahRanges, 2, 1, 76), 76);
    assert.equal(countMemorizedInSubRangeFromEncoded(summary.memorizedSurahRanges, 2, 77, 141), 0);
    assert.equal(countMemorizedInSubRangeFromEncoded(summary.memorizedSurahRanges, 2, 142, 202), 61);
    assert.equal(countMemorizedInSubRangeFromEncoded(summary.memorizedSurahRanges, 2, 203, 252), 0);
  });

  it("detects identical vs changed summary-relevant snapshots accurately", () => {
    const base = {
      santriId: "s1",
      jenis: "ziyadah",
      surahId: 78,
      ayatMulai: 1,
      ayatSelesai: 20,
      tanggalSetoran: { toMillis: () => 1_700_000_000_000 },
      nilaiKelancaran: 85,
      isSynced: true,
    };
    const notifiedUpdate = {
      ...base,
      notifiedAt: { toMillis: () => 1_700_000_005_000 },
      nilaiKelancaran: 95,
    };
    const ayatChanged = {
      ...base,
      ayatSelesai: 25,
    };

    const snapBase = extractRelevantSnapshot(base);
    const snapNotified = extractRelevantSnapshot(notifiedUpdate);
    const snapAyat = extractRelevantSnapshot(ayatChanged);

    assert.equal(isSameRelevantSnapshot(snapBase, snapNotified), true);
    assert.equal(isSameRelevantSnapshot(snapBase, snapAyat), false);
  });
});
