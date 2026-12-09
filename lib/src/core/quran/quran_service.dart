import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logger/logger.dart';

import 'hafalan_progress.dart';
import 'juz_model.dart';
import 'juz_segment_model.dart';
import 'quran_data.dart';
import 'surah_model.dart';

/// Service for loading and querying Quran data from assets/data/quran.json.
///
/// Singleton — use [QuranService.instance].
/// Must call [initialize()] once before using any query methods,
/// typically in [main()] after Firebase and Hive init.
class QuranService {
  QuranService._();
  static final QuranService instance = QuranService._();

  final _log = Logger();

  QuranData? _data;
  bool _initialized = false;

  // O(1) lookup maps
  final Map<int, SurahModel> _surahById   = {};
  final Map<int, JuzModel>   _juzByNumber = {};

  // In-memory cache for progress calculation
  final Map<String, OverallHafalanProgress> _progressCache = {};

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final raw  = await rootBundle.loadString('assets/data/quran.json');
      final json = jsonDecode(raw) as Map<String, dynamic>;
      _data = QuranData.fromJson(json);

      for (final s in _data!.surahs) {
        _surahById[s.id] = s;
      }
      for (final j in _data!.juz) {
        _juzByNumber[j.number] = j;
      }

      _initialized = true;
      _log.i('QuranService initialized: '
          '${_data!.surahs.length} surahs, '
          '${_data!.juz.length} juz');
    } catch (e, st) {
      _log.e('QuranService.initialize failed', error: e, stackTrace: st);
    }
  }

  /// FOR TESTING ONLY: inject pre-built [QuranData] without loading assets.
  /// Resets the singleton state so each test can start fresh.
  // ignore: invalid_use_of_visible_for_testing_member
  void injectForTest(QuranData data) {
    _data = data;
    _surahById.clear();
    _juzByNumber.clear();
    _progressCache.clear();
    for (final s in data.surahs) {
      _surahById[s.id] = s;
    }
    for (final j in data.juz) {
      _juzByNumber[j.number] = j;
    }
    _initialized = true;
  }

  void _assertInitialized() {
    assert(_initialized,
        'QuranService not initialized. Call initialize() first.');
  }

  // ── Surah queries ─────────────────────────────────────────────────────────

  List<SurahModel> getAllSurahs() {
    _assertInitialized();
    return List.unmodifiable(_data!.surahs);
  }

  SurahModel? getSurahById(int id) {
    _assertInitialized();
    return _surahById[id];
  }

  /// All surahs that appear (at least partially) in a given juz.
  List<SurahModel> getSurahsByJuz(int juzNumber) {
    _assertInitialized();
    return _data!.surahs
        .where((s) => s.juzNumbers.contains(juzNumber))
        .toList();
  }

  // ── Juz queries ───────────────────────────────────────────────────────────

  List<JuzModel> getAllJuz() {
    _assertInitialized();
    return List.unmodifiable(_data!.juz);
  }

  JuzModel? getJuzByNumber(int number) {
    _assertInitialized();
    return _juzByNumber[number];
  }

  int getTotalAyatInJuz(int juzNumber) {
    _assertInitialized();
    return _juzByNumber[juzNumber]?.totalAyat ?? 0;
  }

  int getTotalAyatForJuzList(List<int> juzNumbers) {
    _assertInitialized();
    return juzNumbers.fold(0, (sum, n) => sum + getTotalAyatInJuz(n));
  }

  // ── Validation ────────────────────────────────────────────────────────────

  bool isValidAyatRange({
    required int surahId,
    required int ayatStart,
    required int ayatEnd,
  }) {
    _assertInitialized();
    final surah = _surahById[surahId];
    if (surah == null) return false;
    return ayatStart >= 1 &&
        ayatEnd <= surah.ayatCount &&
        ayatStart <= ayatEnd;
  }

  // ── Progress calculation ──────────────────────────────────────────────────

  static String _computeCacheKey(List<Map<String, int>> segments) {
    if (segments.isEmpty) return 'empty';
    final sb = StringBuffer();
    for (int i = 0; i < segments.length; i++) {
      final seg = segments[i];
      sb.write('${seg['surah_id']}:${seg['ayat_start']}-${seg['ayat_end']};');
    }
    return sb.toString();
  }

  void _cacheProgress(String key, OverallHafalanProgress progress) {
    if (_progressCache.length >= 200) {
      final keysToRemove = _progressCache.keys.take(50).toList();
      for (final k in keysToRemove) {
        _progressCache.remove(k);
      }
    }
    _progressCache[key] = progress;
  }

  void clearProgressCache() {
    _progressCache.clear();
  }

  /// Asynchronously calculates hafalan progress with multi-tier optimization:
  /// 1. Fast in-memory cache lookup ($O(1)$).
  /// 2. If [memorizedSegments] count is small (< 80), calculates synchronously (< 0.2ms).
  /// 3. If segments count is large, offloads to background Isolate via Flutter [compute]
  ///    to prevent UI thread freeze (keeps 60/120 FPS).
  Future<OverallHafalanProgress> calculateProgressAsync(
    List<Map<String, int>> memorizedSegments,
  ) async {
    _assertInitialized();

    final key = _computeCacheKey(memorizedSegments);
    final cached = _progressCache[key];
    if (cached != null) return cached;

    if (memorizedSegments.length < 80) {
      return calculateProgress(memorizedSegments);
    }

    try {
      final result = await compute(
        _isolateCalculateProgress,
        _IsolateProgressArgs(_data!, memorizedSegments),
      );
      _cacheProgress(key, result);
      return result;
    } catch (_) {
      return calculateProgress(memorizedSegments);
    }
  }

  /// Calculates hafalan progress per juz for a santri.
  /// Results are cached in memory for repeated lookups.
  ///
  /// [memorizedSegments]: list of memorized ranges, each with keys:
  /// - surah_id  (int)
  /// - ayat_start (int)
  /// - ayat_end   (int)
  OverallHafalanProgress calculateProgress(
    List<Map<String, int>> memorizedSegments,
  ) {
    _assertInitialized();

    final key = _computeCacheKey(memorizedSegments);
    final cached = _progressCache[key];
    if (cached != null) return cached;

    // Group memorized ranges by surah_id
    final Map<int, List<_AyatRange>> bySurah = {};
    for (final seg in memorizedSegments) {
      final sid = seg['surah_id']!;
      bySurah.putIfAbsent(sid, () => []).add(
        _AyatRange(seg['ayat_start']!, seg['ayat_end']!),
      );
    }

    final juzProgressList = <JuzProgress>[];

    for (final juz in _data!.juz) {
      final surahProgressList = <SurahProgress>[];
      int juzMemorized = 0;

      for (final juzSeg in juz.surahs) {
        final surah = _surahById[juzSeg.surahId];
        if (surah == null) continue;

        final surahSegInJuz = surah.segmentForJuz(juz.number);
        if (surahSegInJuz == null) continue;

        final ranges = bySurah[surah.id] ?? [];
        final memorizedSet = _collectMemorizedInRangeStatic(
          ranges:     ranges,
          rangeStart: surahSegInJuz.ayatStart,
          rangeEnd:   surahSegInJuz.ayatEnd,
        );

        juzMemorized += memorizedSet.length;
        surahProgressList.add(SurahProgress(
          surahId:        surah.id,
          surahName:      surah.name,
          totalAyat:      surahSegInJuz.ayatEnd - surahSegInJuz.ayatStart + 1,
          memorizedAyat:  memorizedSet.length,
          memorizedAyats: memorizedSet,
        ));
      }

      juzProgressList.add(JuzProgress(
        juzNumber:         juz.number,
        totalAyat:         juz.totalAyat,
        memorizedAyat:     juzMemorized,
        surahProgressList: surahProgressList,
      ));
    }

    final totalMemorized = juzProgressList.fold<int>(
      0,
      (sum, j) => sum + j.memorizedAyat,
    );

    final result = OverallHafalanProgress(
      totalAyatQuran:  _data!.surahs.fold(0, (s, x) => s + x.ayatCount),
      totalMemorized:  totalMemorized,
      juzProgressList: juzProgressList,
    );

    _cacheProgress(key, result);
    return result;
  }

  /// Returns all segments for a list of target juz numbers.
  List<JuzSegmentModel> getSegmentsForJuzList(List<int> juzNumbers) {
    _assertInitialized();
    return juzNumbers
        .expand((n) => _juzByNumber[n]?.surahs ?? <JuzSegmentModel>[])
        .toList();
  }
}

class _AyatRange {
  final int start;
  final int end;
  const _AyatRange(this.start, this.end);
}

class _IsolateProgressArgs {
  final QuranData data;
  final List<Map<String, int>> segments;
  const _IsolateProgressArgs(this.data, this.segments);
}

OverallHafalanProgress _isolateCalculateProgress(_IsolateProgressArgs args) {
  final data = args.data;
  final memorizedSegments = args.segments;

  final Map<int, SurahModel> surahById = {
    for (final s in data.surahs) s.id: s,
  };

  final Map<int, List<_AyatRange>> bySurah = {};
  for (final seg in memorizedSegments) {
    final sid = seg['surah_id']!;
    bySurah.putIfAbsent(sid, () => []).add(
      _AyatRange(seg['ayat_start']!, seg['ayat_end']!),
    );
  }

  final juzProgressList = <JuzProgress>[];

  for (final juz in data.juz) {
    final surahProgressList = <SurahProgress>[];
    int juzMemorized = 0;

    for (final juzSeg in juz.surahs) {
      final surah = surahById[juzSeg.surahId];
      if (surah == null) continue;

      final surahSegInJuz = surah.segmentForJuz(juz.number);
      if (surahSegInJuz == null) continue;

      final ranges = bySurah[surah.id] ?? [];
      final memorizedSet = _collectMemorizedInRangeStatic(
        ranges: ranges,
        rangeStart: surahSegInJuz.ayatStart,
        rangeEnd: surahSegInJuz.ayatEnd,
      );

      juzMemorized += memorizedSet.length;
      surahProgressList.add(SurahProgress(
        surahId: surah.id,
        surahName: surah.name,
        totalAyat: surahSegInJuz.ayatEnd - surahSegInJuz.ayatStart + 1,
        memorizedAyat: memorizedSet.length,
        memorizedAyats: memorizedSet,
      ));
    }

    juzProgressList.add(JuzProgress(
      juzNumber: juz.number,
      totalAyat: juz.totalAyat,
      memorizedAyat: juzMemorized,
      surahProgressList: surahProgressList,
    ));
  }

  final totalMemorized = juzProgressList.fold<int>(
    0,
    (sum, j) => sum + j.memorizedAyat,
  );

  return OverallHafalanProgress(
    totalAyatQuran: data.surahs.fold(0, (s, x) => s + x.ayatCount),
    totalMemorized: totalMemorized,
    juzProgressList: juzProgressList,
  );
}

Set<int> _collectMemorizedInRangeStatic({
  required List<_AyatRange> ranges,
  required int rangeStart,
  required int rangeEnd,
}) {
  if (ranges.isEmpty) return const {};
  final memorized = <int>{};
  for (final r in ranges) {
    if (r.end < rangeStart || r.start > rangeEnd) continue;

    final s = r.start < rangeStart ? rangeStart : r.start;
    final e = r.end > rangeEnd ? rangeEnd : r.end;
    for (int a = s; a <= e; a++) {
      memorized.add(a);
    }
  }
  return Set.unmodifiable(memorized);
}