import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_halaqoh/src/core/quran/quran_data.dart';
import 'package:my_halaqoh/src/core/quran/quran_service.dart';

void main() {
  late QuranData quranData;

  setUpAll(() {
    final file = File('assets/data/quran.json');
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    quranData = QuranData.fromJson(json);
    QuranService.instance.injectForTest(quranData);
  });

  group('Pesantren Quran Data & Progress Specifications', () {
    test('Total Quran ayat count equals 6236 across 30 juz', () {
      final totalAyat = quranData.juz.fold<int>(0, (sum, j) => sum + j.totalAyat);
      expect(totalAyat, equals(6236));
    });

    test('Total Quran ayat count from surahs equals 6236', () {
      final totalAyat = quranData.surahs.fold<int>(0, (sum, s) => sum + s.ayatCount);
      expect(totalAyat, equals(6236));
    });

    test('Juz 1 to 5 retain standard normal mushaf boundaries', () {
      final j1 = QuranService.instance.getJuzByNumber(1)!;
      final j2 = QuranService.instance.getJuzByNumber(2)!;
      final j3 = QuranService.instance.getJuzByNumber(3)!;
      final j4 = QuranService.instance.getJuzByNumber(4)!;
      final j5 = QuranService.instance.getJuzByNumber(5)!;

      expect(j1.totalAyat, equals(148)); // Al-Fatihah (7) + Al-Baqarah 1-141 (141)
      expect(j2.totalAyat, equals(111)); // Al-Baqarah 142-252 (111)
      expect(j3.totalAyat, equals(126)); // Al-Baqarah 253-286 (34) + Ali-Imran 1-92 (92)
      expect(j4.totalAyat, equals(131)); // Ali-Imran 93-200 (108) + An-Nisa' 1-23 (23)
      expect(j5.totalAyat, equals(124)); // An-Nisa' 24-147 (124)
    });

    test('Juz 26 completes when Surah 46 to 50 are fully memorized (165 ayat)', () {
      final j26 = QuranService.instance.getJuzByNumber(26)!;
      expect(j26.totalAyat, equals(165));
      expect(j26.surahIds, equals([46, 47, 48, 49, 50]));

      // Santri memorizes Al-Ahqaf s/d Qaaf
      final segments = [
        {'surah_id': 46, 'ayat_start': 1, 'ayat_end': 35},
        {'surah_id': 47, 'ayat_start': 1, 'ayat_end': 38},
        {'surah_id': 48, 'ayat_start': 1, 'ayat_end': 29},
        {'surah_id': 49, 'ayat_start': 1, 'ayat_end': 18},
        {'surah_id': 50, 'ayat_start': 1, 'ayat_end': 45},
      ];

      final progress = QuranService.instance.calculateProgress(segments);
      final p26 = progress.juzProgressList.firstWhere((j) => j.juzNumber == 26);

      expect(p26.memorizedAyat, equals(165));
      expect(p26.isComplete, isTrue);
      expect(p26.percentage, equals(1.0));
      expect(progress.completedJuz, equals(1));
    });

    test('Juz 27 has Adz-Dzariyat (all 60 ayat) and completes with Surah 51 to 57 (429 ayat)', () {
      final j27 = QuranService.instance.getJuzByNumber(27)!;
      expect(j27.totalAyat, equals(429));
      expect(j27.surahIds, equals([51, 52, 53, 54, 55, 56, 57]));

      final dzariyatSeg = j27.segmentForSurah(51)!;
      expect(dzariyatSeg.ayatStart, equals(1));
      expect(dzariyatSeg.ayatEnd, equals(60));

      final segments = [
        {'surah_id': 51, 'ayat_start': 1, 'ayat_end': 60},
        {'surah_id': 52, 'ayat_start': 1, 'ayat_end': 49},
        {'surah_id': 53, 'ayat_start': 1, 'ayat_end': 62},
        {'surah_id': 54, 'ayat_start': 1, 'ayat_end': 55},
        {'surah_id': 55, 'ayat_start': 1, 'ayat_end': 78},
        {'surah_id': 56, 'ayat_start': 1, 'ayat_end': 96},
        {'surah_id': 57, 'ayat_start': 1, 'ayat_end': 29},
      ];

      final progress = QuranService.instance.calculateProgress(segments);
      final p27 = progress.juzProgressList.firstWhere((j) => j.juzNumber == 27);

      expect(p27.memorizedAyat, equals(429));
      expect(p27.isComplete, isTrue);
      expect(p27.percentage, equals(1.0));
    });

    test('Juz 25 completes with Surah 42 to 45 (238 ayat)', () {
      final j25 = QuranService.instance.getJuzByNumber(25)!;
      expect(j25.totalAyat, equals(238));
      expect(j25.surahIds, equals([42, 43, 44, 45]));

      final segments = [
        {'surah_id': 42, 'ayat_start': 1, 'ayat_end': 53},
        {'surah_id': 43, 'ayat_start': 1, 'ayat_end': 89},
        {'surah_id': 44, 'ayat_start': 1, 'ayat_end': 59},
        {'surah_id': 45, 'ayat_start': 1, 'ayat_end': 37},
      ];

      final progress = QuranService.instance.calculateProgress(segments);
      final p25 = progress.juzProgressList.firstWhere((j) => j.juzNumber == 25);

      expect(p25.memorizedAyat, equals(238));
      expect(p25.isComplete, isTrue);
      expect(p25.percentage, equals(1.0));
    });

    test('Juz 24 contains Fushshilat utuh (54 ayat) and Az-Zumar (75 ayat)', () {
      final j24 = QuranService.instance.getJuzByNumber(24)!;
      expect(j24.totalAyat, equals(214)); // Az-Zumar (75) + Ghafir (85) + Fushshilat (54)
      expect(j24.surahIds, equals([39, 40, 41]));

      final fushshilatSeg = j24.segmentForSurah(41)!;
      expect(fushshilatSeg.ayatStart, equals(1));
      expect(fushshilatSeg.ayatEnd, equals(54));
    });

    test('Juz 30 has 564 ayat across 37 surahs', () {
      final j30 = QuranService.instance.getJuzByNumber(30)!;
      expect(j30.totalAyat, equals(564));
      expect(j30.surahs.length, equals(37));
      expect(j30.surahIds.first, equals(78));
      expect(j30.surahIds.last, equals(114));
    });
  });
}
