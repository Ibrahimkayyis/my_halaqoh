import 'package:shared_preferences/shared_preferences.dart';

/// Persists per-halaqoh full-seed watermarks in [SharedPreferences] so that
/// offline-first repositories only perform a one-time full Firestore seed on
/// fresh installs or after logout, and attach bounded sliding-window realtime
/// listeners on all subsequent cold starts.
///
/// Stored values:
/// - `null`  : never seeded on this device → must run full seed.
/// - `true`  : full-seeded and remote had >= 1 record (auto-heals if Hive was
///             unexpectedly wiped/corrupted).
/// - `false` : full-seeded and remote had 0 records (prevents repeated full
///             scans for brand-new/empty halaqohs).
class SyncWatermarkService {
  static const String _hafalanPrefix = 'hafalan_full_seeded_';
  static const String _absensiPrefix = 'absensi_full_seeded_';

  /// Returns `null` if [halaqohId] has never been full-seeded for hafalan,
  /// `true` if seeded with records, or `false` if seeded empty.
  Future<bool?> getHafalanSeedState(String halaqohId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_hafalanPrefix$halaqohId';
      if (!prefs.containsKey(key)) return null;
      return prefs.getBool(key);
    } catch (_) {
      return null;
    }
  }

  Future<void> markHafalanSeeded(
    String halaqohId, {
    required bool hadRecords,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_hafalanPrefix$halaqohId', hadRecords);
    } catch (_) {}
  }

  /// Returns `null` if [halaqohId] has never been full-seeded for absensi,
  /// `true` if seeded with records, or `false` if seeded empty.
  Future<bool?> getAbsensiSeedState(String halaqohId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_absensiPrefix$halaqohId';
      if (!prefs.containsKey(key)) return null;
      return prefs.getBool(key);
    } catch (_) {
      return null;
    }
  }

  Future<void> markAbsensiSeeded(
    String halaqohId, {
    required bool hadRecords,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_absensiPrefix$halaqohId', hadRecords);
    } catch (_) {}
  }

  /// Clears all hafalan & absensi sync watermarks.
  /// Must be called whenever local Hive caches are wiped (logout / eviction /
  /// account deletion) so the next login cleanly re-seeds full history.
  Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keysToRemove = prefs
          .getKeys()
          .where(
            (k) => k.startsWith(_hafalanPrefix) || k.startsWith(_absensiPrefix),
          )
          .toList();
      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }
}
