import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:my_halaqoh/src/core/services/activity_log_service.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/local/master_data_local_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/source/abstract/guru_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/guru_repository.dart';

class GuruRepositoryImpl implements GuruRepository {
  final GuruRemoteDataSource _remote;
  final MasterDataLocalDataSource _local;
  final ActivityLogService _activityLog;

  GuruRepositoryImpl(this._remote, this._local, this._activityLog);

  @override
  Stream<List<GuruModel>> watchAll() {
    return _remote.watchAll().map((list) {
      // Side-effect: update Hive cache on every Firestore change
      unawaited(_local.cacheGuru(list));
      return list;
    });
  }

  @override
  Stream<List<GuruModel>> watchById(String id) {
    return _remote.watchById(id).map((list) {
      unawaited(_local.cacheGuru(list));
      return list;
    });
  }

  @override
  Future<Either<String, List<GuruModel>>> getAll() async {
    try {
      final list = await _remote.getAll();
      await _local.cacheGuru(list);
      return Right(list);
    } catch (e) {
      // Fallback to local cache
      final cached = _local.getAllGuru();
      if (cached.isNotEmpty) return Right(cached);
      return Left('Gagal memuat data guru: $e');
    }
  }

  @override
  Future<Either<String, GuruModel>> getById(String id) async {
    try {
      final model = await _remote.getById(id);
      if (model == null) return const Left('Guru tidak ditemukan');
      return Right(model);
    } catch (e) {
      return Left('Gagal memuat guru: $e');
    }
  }

  @override
  Future<Either<String, void>> update(GuruModel model) async {
    try {
      await _remote.update(model);
      await _local.putGuru(model);
      unawaited(_activityLog.log(
        action: 'update',
        module: 'guru',
        entityId: model.id,
        entityName: model.nama,
        description: 'Memperbarui data guru: ${model.nama}',
      ));
      return const Right(null);
    } catch (e) {
      return Left('Gagal mengupdate guru: $e');
    }
  }
}
