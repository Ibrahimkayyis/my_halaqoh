import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:logger/logger.dart';
import 'package:my_halaqoh/src/core/services/activity_log_service.dart';
import '../../domain/models/hafalan_santri_model.dart';
import '../../domain/repositories/hafalan_santri_repository.dart';
import '../datasources/local/hafalan_santri_local_data_source.dart';
import '../datasources/remote/source/abstract/hafalan_santri_remote_datasource.dart';

class HafalanSantriRepositoryImpl implements HafalanSantriRepository {
  final HafalanSantriLocalDataSource _local;
  final HafalanSantriRemoteDataSource _remote;
  final ActivityLogService _activityLog;
  final _log = Logger();

  HafalanSantriRepositoryImpl(this._local, this._remote, this._activityLog);

  @override
  Future<Either<String, HafalanSantriModel>> addHafalan(HafalanSantriModel hafalan) async {
    try {
      // 1. Save to Local Hive (Offline-First)
      // Ensure isSynced is false initially
      final localModel = hafalan.copyWith(isSynced: false);
      await _local.put(localModel);

      // 2. Try to sync to remote immediately
      _trySyncNow(localModel);

      unawaited(_activityLog.log(
        action: 'add_hafalan',
        module: 'hafalan',
        entityId: localModel.id,
        entityName: localModel.surahName,
        description: 'Menyimpan setoran hafalan ${localModel.jenis} ${localModel.surahName} untuk santri ${localModel.santriId}',
      ));

      return Right(localModel);
    } catch (e, st) {
      _log.e('Failed to add hafalan locally', error: e, stackTrace: st);
      return Left('Gagal menyimpan data hafalan secara lokal: $e');
    }
  }

  Future<void> _trySyncNow(HafalanSantriModel model) async {
    try {
      final syncedModel = await _remote.put(model);
      await _local.put(syncedModel);
    } catch (e) {
      _log.w('Immediate sync failed, will retry later. Error: $e');
      // Fails silently, stays in Hive with isSynced = false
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
    final pending = _local.getPendingSync();
    if (pending.isEmpty) return;

    _log.i('Syncing ${pending.length} pending hafalan records...');
    
    final syncedIds = <String>[];
    for (final item in pending) {
      try {
        await _remote.put(item);
        syncedIds.add(item.id);
      } catch (e) {
        _log.e('Failed to sync record ${item.id}', error: e);
        // Stop the loop or continue? We should continue to try others.
      }
    }

    if (syncedIds.isNotEmpty) {
      await _local.markAllAsSynced(syncedIds);
      _log.i('Successfully synced ${syncedIds.length} records.');
    }
  }

  @override
  Future<void> seedFromRemoteIfEmpty(String santriId) async {
    // Guard: only fetch from Firestore if the local box has NO records for this santri
    // across all months. Checks Ziyadah (all-time) as a fast proxy since every
    // santri has at least some Ziyadah records if they have any hafalan at all.
    final hasAnyLocal = _local.getAllZiyadahBySantriId(santriId).isNotEmpty ||
        _local.getHafalanBySantriId(santriId, DateTime.now().month, DateTime.now().year).isNotEmpty;

    if (hasAnyLocal) {
      _log.d('seedFromRemoteIfEmpty: local data exists for santriId=$santriId — skipping fetch.');
      return;
    }

    _log.i('seedFromRemoteIfEmpty: Hive box empty for santriId=$santriId. Fetching from Firestore...');
    try {
      final remoteRecords = await _remote.fetchBySantriId(santriId);
      if (remoteRecords.isEmpty) {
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
    _log.i('forceRefreshFromRemote: Fetching all hafalan records from Firestore for santriId=$santriId...');
    try {
      final remoteRecords = await _remote.fetchBySantriId(santriId);
      if (remoteRecords.isNotEmpty) {
        await _local.putAll(remoteRecords);
        _log.i('forceRefreshFromRemote: successfully synced ${remoteRecords.length} records into Hive for santriId=$santriId.');
      } else {
        _log.i('forceRefreshFromRemote: no records found in Firestore for santriId=$santriId.');
      }
    } catch (e, st) {
      _log.e('forceRefreshFromRemote: Firestore fetch failed', error: e, stackTrace: st);
    }
  }

  @override
  Future<void> syncHalaqohFromRemote(String halaqohId) async {
    _log.i('syncHalaqohFromRemote: Fetching all records for halaqohId=$halaqohId...');
    try {
      final remoteRecords = await _remote.fetchByHalaqoh(halaqohId);
      if (remoteRecords.isNotEmpty) {
        await _local.putAll(remoteRecords);
        _log.i('syncHalaqohFromRemote: synced ${remoteRecords.length} records into Hive for halaqohId=$halaqohId.');
      } else {
        _log.i('syncHalaqohFromRemote: no records found in Firestore for halaqohId=$halaqohId.');
      }
    } catch (e, st) {
      _log.e('syncHalaqohFromRemote: Firestore fetch failed', error: e, stackTrace: st);
    }
  }

  @override
  Stream<List<HafalanSantriModel>> watchByHalaqohFromRemote(String halaqohId) {
    return _remote.watchByHalaqoh(halaqohId).asyncMap((list) async {
      await _local.putAll(list);
      return list;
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
    try {
      // 1. Delete from local Hive
      await _local.delete(id);

      // 2. Try to delete from Firestore
      try {
        await _remote.delete(id);
      } catch (e) {
        _log.w('Failed to delete remote record immediately: $e');
        // Fails silently for now, as is typical for offline-first actions
      }

      unawaited(_activityLog.log(
        action: 'delete',
        module: 'hafalan',
        entityId: id,
        description: 'Menghapus data hafalan dengan ID $id',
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
      // 1. Delete all old records
      for (final old in oldRecords) {
        await _local.delete(old.id);
        try {
          await _remote.delete(old.id);
        } catch (e) {
          _log.w('Failed to delete old remote record during update: $e');
        }
      }

      // 2. Add all new records
      for (final newRec in newRecords) {
        await addHafalan(newRec);
      }

      final entityId = newRecords.isNotEmpty
          ? newRecords.first.id
          : (oldRecords.isNotEmpty ? oldRecords.first.id : '');
      unawaited(_activityLog.log(
        action: 'update',
        module: 'hafalan',
        entityId: entityId,
        description:
            'Memperbarui data setoran hafalan (${newRecords.length} surat)',
      ));

      return const Right(null);
    } catch (e, st) {
      _log.e('Failed to update submission group', error: e, stackTrace: st);
      return Left('Gagal memperbarui data setoran hafalan: $e');
    }
  }
}
