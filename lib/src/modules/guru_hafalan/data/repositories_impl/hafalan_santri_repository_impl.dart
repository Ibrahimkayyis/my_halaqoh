import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:logger/logger.dart';
import 'package:my_halaqoh/src/core/services/activity_log_service.dart';
import 'package:my_halaqoh/src/core/services/sync_watermark_service.dart';
import '../../domain/models/hafalan_santri_model.dart';
import '../../domain/repositories/hafalan_santri_repository.dart';
import '../datasources/local/hafalan_santri_local_data_source.dart';
import '../datasources/remote/source/abstract/hafalan_santri_remote_datasource.dart';

class HafalanSantriRepositoryImpl implements HafalanSantriRepository {
  static const Duration incrementalSyncWindow = Duration(days: 7);

  final HafalanSantriLocalDataSource _local;
  final HafalanSantriRemoteDataSource _remote;
  final ActivityLogService _activityLog;
  final SyncWatermarkService? _watermark;
  final DateTime Function() _now;
  final _log = Logger();
  bool _isSyncing = false;

  /// Tracks santriIds already checked against Firestore this session that had
  /// zero records, preventing repeated empty-query reads on scroll/rebuild.
  final Set<String> _seededEmptySantriIds = {};

  /// Deduplicates concurrent full-seed requests for the same halaqohId.
  final Map<String, Future<List<HafalanSantriModel>>> _inFlightHalaqohSeeds = {};

  HafalanSantriRepositoryImpl(
    this._local,
    this._remote,
    this._activityLog, {
    SyncWatermarkService? watermarkService,
    DateTime Function()? clock,
  })  : _watermark = watermarkService,
        _now = clock ?? DateTime.now;

  @override
  void clearSessionCache() {
    _seededEmptySantriIds.clear();
    _inFlightHalaqohSeeds.clear();
  }

  @override
  Future<Either<String, HafalanSantriModel>> addHafalan(HafalanSantriModel hafalan) async {
    final result = await addMultipleHafalan([hafalan]);
    return result.map((list) => list.first);
  }

  @override
  Future<Either<String, List<HafalanSantriModel>>> addMultipleHafalan(
    List<HafalanSantriModel> hafalanList,
  ) async {
    if (hafalanList.isEmpty) return const Right([]);
    try {
      // 1. Save all records to Local Hive in a single batch (Offline-First)
      final localModels =
          hafalanList.map((h) => h.copyWith(isSynced: false)).toList();
      await _local.putAll(localModels);
      for (final m in localModels) {
        _seededEmptySantriIds.remove(m.santriId);
      }

      // 2. Sync to Firestore in background using a single chunked WriteBatch
      unawaited(_trySyncBatchNow(localModels));

      // 3. Record ONE summary activity log for the entire submission
      final first = localModels.first;
      final description = localModels.length == 1
          ? 'Menyimpan setoran hafalan ${first.jenis} ${first.surahName} untuk santri ${first.santriId}'
          : 'Menyimpan setoran hafalan ${first.jenis} (${localModels.length} surat) untuk santri ${first.santriId}';
      unawaited(_activityLog.log(
        action: 'add_hafalan',
        module: 'hafalan',
        entityId: first.id,
        entityName: localModels.length == 1
            ? first.surahName
            : '${localModels.length} Surat',
        description: description,
      ));

      return Right(localModels);
    } catch (e, st) {
      _log.e('Failed to add hafalan locally', error: e, stackTrace: st);
      return Left('Gagal menyimpan data hafalan secara lokal: $e');
    }
  }

  Future<void> _trySyncBatchNow(List<HafalanSantriModel> models) async {
    if (models.isEmpty) return;
    try {
      await _remote.putAll(models);
      await _local.markAllAsSynced(models.map((m) => m.id).toList());
    } catch (e) {
      _log.w('Immediate batch sync failed, will retry later. Error: $e');
      // Fails silently, stays in Hive with isSynced = false
    }
  }

  Future<void> _trySyncReplaceBatchNow({
    required List<String> deleteIds,
    required List<HafalanSantriModel> upsertModels,
  }) async {
    try {
      await _remote.replaceBatch(
        deleteIds: deleteIds,
        upsertModels: upsertModels,
      );
      if (upsertModels.isNotEmpty) {
        await _local.markAllAsSynced(upsertModels.map((m) => m.id).toList());
      }
    } catch (e) {
      _log.w('Immediate replace batch sync failed, will retry later. Error: $e');
    }
  }

  @override
  Stream<List<HafalanSantriModel>> watchHafalanBySantriId(String santriId, int month, int year) {
    return _local.watchHafalanBySantriId(santriId, month, year);
  }

  @override
  Stream<List<HafalanSantriModel>> watchAllZiyadahBySantriId(String santriId) {
    return _local.watchAllZiyadahBySantriId(santriId);
  }

  @override
  List<HafalanSantriModel> getAllHafalanBySantriId(String santriId) {
    return _local.getAllHafalanBySantriId(santriId);
  }

  @override
  Future<void> syncPendingRecords() async {
    if (_isSyncing) return;
    final pending = _local.getPendingSync();
    if (pending.isEmpty) return;

    _isSyncing = true;
    try {
      _log.i('Syncing ${pending.length} pending hafalan records...');

      // Fast path: push all pending records in chunked Firestore WriteBatches
      try {
        await _remote.putAll(pending);
        await _local.markAllAsSynced(pending.map((m) => m.id).toList());
        _log.i('Successfully batch-synced ${pending.length} records.');
        return;
      } catch (batchErr) {
        _log.w('Batch sync failed, falling back to per-record sync: $batchErr');
      }

      // Fallback path: sync individually so partial progress is preserved
      final syncedIds = <String>[];
      for (final item in pending) {
        try {
          await _remote.put(item);
          syncedIds.add(item.id);
        } catch (e) {
          _log.e('Failed to sync record ${item.id}', error: e);
        }
      }

      if (syncedIds.isNotEmpty) {
        await _local.markAllAsSynced(syncedIds);
        _log.i('Successfully synced ${syncedIds.length} records.');
      }
    } finally {
      _isSyncing = false;
    }
  }

  @override
  Future<void> seedFromRemoteIfEmpty(String santriId) async {
    // Guard 1: already verified empty against Firestore during this session.
    if (_seededEmptySantriIds.contains(santriId)) {
      _log.d('seedFromRemoteIfEmpty: santriId=$santriId already checked empty this session — skipping.');
      return;
    }

    // Guard 2: only fetch from Firestore if the local box has NO records for this santri
    // across all months. Checks Ziyadah (all-time) as a fast proxy since every
    // santri has at least some Ziyadah records if they have any hafalan at all.
    final now = _now();
    final hasAnyLocal = _local.getAllZiyadahBySantriId(santriId).isNotEmpty ||
        _local.getHafalanBySantriId(santriId, now.month, now.year).isNotEmpty;

    if (hasAnyLocal) {
      _log.d('seedFromRemoteIfEmpty: local data exists for santriId=$santriId — skipping fetch.');
      return;
    }

    _log.i('seedFromRemoteIfEmpty: Hive box empty for santriId=$santriId. Fetching from Firestore...');
    try {
      final remoteRecords = await _remote.fetchBySantriId(santriId);
      if (remoteRecords.isEmpty) {
        _seededEmptySantriIds.add(santriId);
        _log.i('seedFromRemoteIfEmpty: no records in Firestore for santriId=$santriId.');
        return;
      }
      await _local.putAll(remoteRecords); // isSynced: true via fromFirestore in mapper
      _log.i('seedFromRemoteIfEmpty: seeded ${remoteRecords.length} records into Hive for santriId=$santriId.');
    } catch (e, st) {
      // Non-fatal: screen shows empty state; user can retry by re-opening the screen.
      _log.e('seedFromRemoteIfEmpty: Firestore fetch failed', error: e, stackTrace: st);
    }
  }

  @override
  Future<void> forceRefreshFromRemote(String santriId) async {
    _seededEmptySantriIds.remove(santriId);
    _log.i('forceRefreshFromRemote: Fetching all hafalan records from Firestore for santriId=$santriId...');
    try {
      final remoteRecords = await _remote.fetchBySantriId(santriId);
      if (remoteRecords.isNotEmpty) {
        await _local.putAll(remoteRecords);
        _log.i('forceRefreshFromRemote: successfully synced ${remoteRecords.length} records into Hive for santriId=$santriId.');
      } else {
        _seededEmptySantriIds.add(santriId);
        _log.i('forceRefreshFromRemote: no records found in Firestore for santriId=$santriId.');
      }
    } catch (e, st) {
      _log.e('forceRefreshFromRemote: Firestore fetch failed', error: e, stackTrace: st);
    }
  }

  @override
  Future<void> syncHalaqohFromRemote(String halaqohId) async {
    _seededEmptySantriIds.clear();
    _log.i('syncHalaqohFromRemote: Fetching all records for halaqohId=$halaqohId...');
    try {
      final remoteRecords = await _runDeduplicatedHalaqohSeed(halaqohId);
      if (remoteRecords.isNotEmpty) {
        _log.i('syncHalaqohFromRemote: synced ${remoteRecords.length} records into Hive for halaqohId=$halaqohId.');
      } else {
        _log.i('syncHalaqohFromRemote: no records found in Firestore for halaqohId=$halaqohId.');
      }
    } catch (e, st) {
      _log.e('syncHalaqohFromRemote: Firestore fetch failed', error: e, stackTrace: st);
    }
  }

  Future<List<HafalanSantriModel>> _runDeduplicatedHalaqohSeed(String halaqohId) {
    final existing = _inFlightHalaqohSeeds[halaqohId];
    if (existing != null) return existing;

    final future = () async {
      final remoteRecords = await _remote.fetchByHalaqoh(halaqohId);
      if (remoteRecords.isNotEmpty) {
        await _local.putAllIfChanged(remoteRecords);
      }
      if (_watermark != null) {
        await _watermark.markHafalanSeeded(
          halaqohId,
          hadRecords: remoteRecords.isNotEmpty,
        );
      }
      return remoteRecords;
    }();

    _inFlightHalaqohSeeds[halaqohId] = future;
    future.whenComplete(() => _inFlightHalaqohSeeds.remove(halaqohId));
    return future;
  }

  @override
  Stream<List<HafalanSantriModel>> watchByHalaqohFromRemote(String halaqohId) async* {
    if (_watermark != null) {
      final seedState = await _watermark.getHafalanSeedState(halaqohId);
      final needsFullSeed = seedState == null ||
          (seedState == true && !(await _local.hasAnyRecordsForHalaqoh(halaqohId)));

      if (needsFullSeed) {
        try {
          final seeded = await _runDeduplicatedHalaqohSeed(halaqohId);
          _seededEmptySantriIds.clear();
          if (seeded.isNotEmpty) {
            yield seeded;
          }
        } catch (e, st) {
          _log.e(
            'watchByHalaqohFromRemote: initial full seed failed for halaqohId=$halaqohId',
            error: e,
            stackTrace: st,
          );
        }
      }

      // Attach bounded sliding-window realtime listener (last 7 days) so
      // subsequent cold starts read only recent changes instead of full history.
      final since = _now().subtract(incrementalSyncWindow);
      yield* _watchDeltaStream(halaqohId, since: since);
      return;
    }

    // Fallback without watermark service (legacy / unit tests).
    yield* _watchDeltaStream(halaqohId);
  }

  Stream<List<HafalanSantriModel>> _watchDeltaStream(
    String halaqohId, {
    DateTime? since,
  }) {
    // Delta-only sync: applies only added/modified/removed docs from Firestore
    // docChanges instead of deserializing & rewriting the entire halaqoh on
    // every single document write.
    return _remote.watchByHalaqohChanges(halaqohId, since: since).asyncMap((delta) async {
      var changed = false;
      if (delta.removedIds.isNotEmpty) {
        await _local.deleteAll(delta.removedIds);
        changed = true;
      }
      if (delta.upserted.isNotEmpty) {
        for (final m in delta.upserted) {
          _seededEmptySantriIds.remove(m.santriId);
        }
        final wrote = await _local.putAllIfChanged(delta.upserted);
        if (wrote) changed = true;
      }
      return changed ? delta.upserted : const <HafalanSantriModel>[];
    });
  }

  @override
  List<HafalanSantriModel> getHafalanByHalaqohAndDate(
      List<String> santriIds, DateTime date) {
    return _local.getHafalanByHalaqohAndDate(santriIds, date);
  }


  @override
  List<HafalanSantriModel> getRecentHafalanBySantriIds(
      List<String> santriIds, {int limit = 3}) {
    return _local.getRecentHafalanBySantriIds(santriIds, limit: limit);
  }

  @override
  Stream<void> watchAnyChanges() {
    return _local.watchAnyChanges();
  }

  @override
  Future<Either<String, void>> deleteHafalan(String id) async {
    return deleteMultipleHafalan([id]);
  }

  @override
  Future<Either<String, void>> deleteMultipleHafalan(List<String> ids) async {
    if (ids.isEmpty) return const Right(null);
    try {
      // 1. Delete all records from local Hive in a single batch
      await _local.deleteAll(ids);

      // 2. Delete from Firestore in background using chunked WriteBatch
      unawaited(
        _remote.deleteAll(ids).catchError((Object e) {
          _log.w('Failed to batch-delete remote records immediately: $e');
        }),
      );

      unawaited(_activityLog.log(
        action: 'delete',
        module: 'hafalan',
        entityId: ids.first,
        description: ids.length == 1
            ? 'Menghapus data hafalan dengan ID ${ids.first}'
            : 'Menghapus ${ids.length} data setoran hafalan',
      ));

      return const Right(null);
    } catch (e, st) {
      _log.e('Failed to delete hafalan locally', error: e, stackTrace: st);
      return Left('Gagal menghapus data hafalan secara lokal: $e');
    }
  }

  @override
  Future<Either<String, void>> updateSubmissionGroup({
    required List<HafalanSantriModel> oldRecords,
    required List<HafalanSantriModel> newRecords,
  }) async {
    try {
      final oldIds = oldRecords.map((r) => r.id).toList();
      final newLocalModels =
          newRecords.map((r) => r.copyWith(isSynced: false)).toList();

      // 1. Update local Hive atomically in 2 fast batch operations (instant UI)
      if (oldIds.isNotEmpty) {
        await _local.deleteAll(oldIds);
      }
      if (newLocalModels.isNotEmpty) {
        await _local.putAll(newLocalModels);
      }

      // 2. Sync delete + upsert to Firestore in background using WriteBatch
      unawaited(
        _trySyncReplaceBatchNow(
          deleteIds: oldIds,
          upsertModels: newLocalModels,
        ),
      );

      final entityId = newLocalModels.isNotEmpty
          ? newLocalModels.first.id
          : (oldRecords.isNotEmpty ? oldRecords.first.id : '');
      unawaited(_activityLog.log(
        action: 'update',
        module: 'hafalan',
        entityId: entityId,
        description:
            'Memperbarui data setoran hafalan (${newLocalModels.length} surat)',
      ));

      return const Right(null);
    } catch (e, st) {
      _log.e('Failed to update submission group', error: e, stackTrace: st);
      return Left('Gagal memperbarui data setoran hafalan: $e');
    }
  }
}
