import rawQuranData from "./data/quran.json";

export interface JuzMapping {
  juz: number;
  ayat_start: number;
  ayat_end: number;
}

export interface SurahMeta {
  id: number;
  name: string;
  arabic_name: string;
  ayat_count: number;
  juz_mappings: JuzMapping[];
}

export interface JuzSurahSegment {
  surah_id: number;
  ayat_start: number;
  ayat_end: number;
}

export interface JuzMeta {
  number: number;
  total_ayat: number;
  surahs: JuzSurahSegment[];
}

export interface QuranMetadata {
  surahs: SurahMeta[];
  juz: JuzMeta[];
}

export interface AyatRange {
  start: number;
  end: number;
}

/**
 * Minimal Firestore-agnostic input shape for a single `/hafalan_santri/{docId}` record.
 */
export interface RawHafalanRecord {
  santriId?: unknown;
  jenis?: unknown;
  surahId?: unknown;
  surahNumber?: unknown;
  ayatMulai?: unknown;
  ayatSelesai?: unknown;
  tanggalSetoranMs?: number | null;
}

/**
 * Pure computed summary output (Firestore Timestamps are attached at persistence time).
 */
export interface ComputedSantriHafalanSummary {
  santriId: string;
  /** Ratio 0.0..1.0 per juz (key "1".."30") = min(1, juzMemorized / totalAyatInJuz) */
  juzProgressMap: Record<string, number>;
  /** Exact unique memorized ayat count per juz (key "1".."30") */
  juzMemorizedAyatMap: Record<string, number>;
  /**
   * Merged Ziyadah ayat intervals per surahId (e.g. {"2": "1-76,142-202", "78": "1-40"}).
   * Losslessly enables exact sub-range progress calculation for Program Reguler
   * (e.g. Ash-Shaff 1-5/6-14, Al-Baqarah 1-76/77-141/142-202/203-252).
   */
  memorizedSurahRanges: Record<string, string>;
  /** Juz numbers (1..30) with 100% unique ayat memorized (juzMemorized >= j.total_ayat) */
  completedJuzList: number[];
  /** Total unique Ziyadah ayat memorized across all 30 juz */
  totalMemorizedAyat: number;
  /** Total Ziyadah documents belonging to this santri */
  totalZiyadahRecords: number;
  /** Epoch ms of latest Ziyadah `tanggalSetoran` (or null if none) */
  lastSetoranMs: number | null;
}

export interface HafalanRelevantSnapshot {
  santriId: string;
  isZiyadah: boolean;
  surahId: number;
  ayatMulai: number;
  ayatSelesai: number;
  tanggalSetoranMs: number | null;
}

const quranData = rawQuranData as unknown as QuranMetadata;

const surahByIdMap = new Map<number, SurahMeta>();
for (const s of quranData.surahs) {
  surahByIdMap.set(s.id, s);
}

const juzByNumberMap = new Map<number, JuzMeta>();
for (const j of quranData.juz) {
  juzByNumberMap.set(j.number, j);
}

export function getQuranMetadata(): QuranMetadata {
  return quranData;
}

/**
 * Mirrors Web Admin `mapHafalanDoc` (`kehadiran-santri.queries.ts:120-121`):
 * any jenis containing "mura" (case-insensitive) is Murajaah; otherwise Ziyadah.
 */
export function isZiyadahJenis(rawJenis: unknown): boolean {
  const normalized = String(rawJenis ?? "ziyadah").toLowerCase().trim();
  return !normalized.includes("mura");
}

function toFinitePositiveInt(val: unknown): number {
  if (typeof val !== "number" || !Number.isFinite(val)) return 0;
  const n = Math.trunc(val);
  return n > 0 ? n : 0;
}

/**
 * Extracts epoch milliseconds from a Firestore Timestamp-like object, Date, or number.
 */
export function extractTimestampMs(val: unknown): number | null {
  if (val == null) return null;
  if (typeof val === "number" && Number.isFinite(val)) return val;
  if (val instanceof Date && Number.isFinite(val.getTime())) return val.getTime();
  if (typeof val === "object") {
    const maybeTs = val as { toMillis?: () => number; toDate?: () => Date };
    if (typeof maybeTs.toMillis === "function") {
      const ms = maybeTs.toMillis();
      return Number.isFinite(ms) ? ms : null;
    }
    if (typeof maybeTs.toDate === "function") {
      const d = maybeTs.toDate();
      return d instanceof Date && Number.isFinite(d.getTime()) ? d.getTime() : null;
    }
  }
  return null;
}

/**
 * Extracts all fields of a Firestore `hafalan_santri` document that can affect
 * `santri_hafalan_summary`. Used to skip no-op updates (such as `notifiedAt`,
 * `isSynced`, scores, or notes).
 */
export function extractRelevantSnapshot(
  data: Record<string, unknown> | undefined
): HafalanRelevantSnapshot | null {
  if (!data) return null;
  const santriId = typeof data.santriId === "string" ? data.santriId.trim() : "";
  const surahId =
    toFinitePositiveInt(data.surahId) || toFinitePositiveInt(data.surahNumber);
  const ayatMulai = toFinitePositiveInt(data.ayatMulai);
  const ayatSelesai = toFinitePositiveInt(data.ayatSelesai);
  const tanggalSetoranMs =
    extractTimestampMs(data.tanggalSetoran) ??
    extractTimestampMs(data.createdAt) ??
    extractTimestampMs(data.tanggal);

  return {
    santriId,
    isZiyadah: isZiyadahJenis(data.jenis),
    surahId,
    ayatMulai,
    ayatSelesai,
    tanggalSetoranMs,
  };
}

/**
 * Returns `true` if two snapshots have identical summary-relevant fields.
 */
export function isSameRelevantSnapshot(
  a: HafalanRelevantSnapshot | null,
  b: HafalanRelevantSnapshot | null
): boolean {
  if (a === b) return true;
  if (!a || !b) return false;
  return (
    a.santriId === b.santriId &&
    a.isZiyadah === b.isZiyadah &&
    a.surahId === b.surahId &&
    a.ayatMulai === b.ayatMulai &&
    a.ayatSelesai === b.ayatSelesai &&
    a.tanggalSetoranMs === b.tanggalSetoranMs
  );
}

/**
 * Merges overlapping or adjacent inclusive integer intervals `[start, end]`.
 * Example: `[{1, 50}, {30, 76}, {77, 141}]` -> `[{1, 141}]`.
 */
export function mergeAyatRanges(ranges: AyatRange[]): AyatRange[] {
  if (ranges.length === 0) return [];
  const sorted = ranges
    .map((r) => ({
      start: Math.min(r.start, r.end),
      end: Math.max(r.start, r.end),
    }))
    .filter((r) => r.start > 0 && r.end > 0)
    .sort((a, b) => a.start - b.start || a.end - b.end);

  if (sorted.length === 0) return [];

  const merged: AyatRange[] = [sorted[0]];
  for (let i = 1; i < sorted.length; i++) {
    const curr = sorted[i];
    const last = merged[merged.length - 1];
    if (curr.start <= last.end + 1) {
      if (curr.end > last.end) {
        last.end = curr.end;
      }
    } else {
      merged.push({ start: curr.start, end: curr.end });
    }
  }
  return merged;
}

/**
 * Encodes merged ranges to a compact Firestore-friendly string.
 * Example: `[{1, 76}, {142, 202}]` -> `"1-76,142-202"`; single ayat `[{5, 5}]` -> `"5-5"`.
 */
export function encodeAyatRanges(ranges: AyatRange[]): string {
  return ranges.map((r) => `${r.start}-${r.end}`).join(",");
}

/**
 * Decodes compact encoded range strings back into inclusive `AyatRange[]`.
 */
export function decodeAyatRanges(encoded: string): AyatRange[] {
  if (!encoded) return [];
  const result: AyatRange[] = [];
  for (const part of encoded.split(",")) {
    const trimmed = part.trim();
    if (!trimmed) continue;
    const [sRaw, eRaw] = trimmed.split("-");
    const start = Number.parseInt(sRaw, 10);
    const end = eRaw !== undefined ? Number.parseInt(eRaw, 10) : start;
    if (Number.isFinite(start) && Number.isFinite(end) && start > 0 && end >= start) {
      result.push({ start, end });
    }
  }
  return result;
}

/**
 * Computes the complete, exact hafalan summary for a single santri.
 *
 * Parity guarantee: mirrors Web Admin `calculateSantriHafalan()` and Mobile
 * `QuranService.calculateProgress()` using the exact same `quran.json`.
 */
export function computeSantriHafalanSummary(
  santriId: string,
  records: RawHafalanRecord[]
): ComputedSantriHafalanSummary {
  const rangesBySurah = new Map<number, AyatRange[]>();
  let totalZiyadahRecords = 0;
  let lastSetoranMs: number | null = null;

  for (const r of records) {
    const recSantriId = typeof r.santriId === "string" ? r.santriId.trim() : "";
    if (recSantriId !== santriId) continue;
    if (!isZiyadahJenis(r.jenis)) continue;

    totalZiyadahRecords++;

    if (
      typeof r.tanggalSetoranMs === "number" &&
      Number.isFinite(r.tanggalSetoranMs) &&
      (lastSetoranMs === null || r.tanggalSetoranMs > lastSetoranMs)
    ) {
      lastSetoranMs = r.tanggalSetoranMs;
    }

    const sid =
      toFinitePositiveInt(r.surahId) || toFinitePositiveInt(r.surahNumber);
    if (sid < 1 || sid > 114) continue;

    const surahMeta = surahByIdMap.get(sid);
    if (!surahMeta) continue;

    const rawStart = toFinitePositiveInt(r.ayatMulai);
    const rawEnd = toFinitePositiveInt(r.ayatSelesai);
    if (rawStart <= 0 || rawEnd <= 0) continue;

    const start = Math.max(1, Math.min(rawStart, rawEnd));
    const end = Math.min(surahMeta.ayat_count, Math.max(rawStart, rawEnd));
    if (start > end) continue;

    const existing = rangesBySurah.get(sid);
    if (existing) {
      existing.push({ start, end });
    } else {
      rangesBySurah.set(sid, [{ start, end }]);
    }
  }

  // Merge ranges per surah once so both Juz aggregation & memorizedSurahRanges
  // are compact, exact, and O(K) without redundant nested loops.
  const mergedBySurah = new Map<number, AyatRange[]>();
  const memorizedSurahRanges: Record<string, string> = {};

  for (const [sid, rawRanges] of rangesBySurah.entries()) {
    const merged = mergeAyatRanges(rawRanges);
    if (merged.length > 0) {
      mergedBySurah.set(sid, merged);
      memorizedSurahRanges[String(sid)] = encodeAyatRanges(merged);
    }
  }

  // Evaluate each Juz (1..30) using the exact same juz_mappings logic as Web & Mobile
  const juzProgressMap: Record<string, number> = {};
  const juzMemorizedAyatMap: Record<string, number> = {};
  const completedJuzList: number[] = [];
  let totalMemorizedAyat = 0;

  for (const j of quranData.juz) {
    let juzMemorized = 0;

    for (const seg of j.surahs) {
      const surahMeta = surahByIdMap.get(seg.surah_id);
      const surahSegInJuz =
        surahMeta?.juz_mappings.find((m) => m.juz === j.number) ?? {
          juz: j.number,
          ayat_start: seg.ayat_start,
          ayat_end: seg.ayat_end,
        };

      const mergedRanges = mergedBySurah.get(seg.surah_id);
      if (!mergedRanges || mergedRanges.length === 0) continue;

      // Since mergedRanges are disjoint & sorted, intersection counts sum directly
      for (const r of mergedRanges) {
        if (r.end < surahSegInJuz.ayat_start || r.start > surahSegInJuz.ayat_end) {
          continue;
        }
        const s = Math.max(r.start, surahSegInJuz.ayat_start);
        const e = Math.min(r.end, surahSegInJuz.ayat_end);
        if (s <= e) {
          juzMemorized += e - s + 1;
        }
      }
    }

    const isComplete = j.total_ayat > 0 && juzMemorized >= j.total_ayat;
    if (isComplete) {
      completedJuzList.push(j.number);
    }

    totalMemorizedAyat += juzMemorized;
    const ratio =
      j.total_ayat > 0 ? Math.min(1, Math.max(0, juzMemorized / j.total_ayat)) : 0;

    const key = String(j.number);
    juzProgressMap[key] = ratio;
    juzMemorizedAyatMap[key] = juzMemorized;
  }

  completedJuzList.sort((a, b) => a - b);

  return {
    santriId,
    juzProgressMap,
    juzMemorizedAyatMap,
    memorizedSurahRanges,
    completedJuzList,
    totalMemorizedAyat,
    totalZiyadahRecords,
    lastSetoranMs,
  };
}

/**
 * Helper to count memorized ayat inside an arbitrary `(surahId, ayatStart, ayatEnd)`
 * range directly from `memorizedSurahRanges` (mirrors Web Admin `countMemorizedInSubRange`).
 * Useful for parity unit tests and verification scripts.
 */
export function countMemorizedInSubRangeFromEncoded(
  memorizedSurahRanges: Record<string, string>,
  surahId: number,
  rangeStart: number,
  rangeEnd: number
): number {
  const encoded = memorizedSurahRanges[String(surahId)];
  if (!encoded || rangeStart > rangeEnd) return 0;
  const ranges = decodeAyatRanges(encoded);
  let total = 0;
  for (const r of ranges) {
    if (r.end < rangeStart || r.start > rangeEnd) continue;
    const s = Math.max(r.start, rangeStart);
    const e = Math.min(r.end, rangeEnd);
    if (s <= e) total += e - s + 1;
  }
  return total;
}

export function getJuzMeta(juzNumber: number): JuzMeta | undefined {
  return juzByNumberMap.get(juzNumber);
}
