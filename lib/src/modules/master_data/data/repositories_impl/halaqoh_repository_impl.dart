import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/local/master_data_local_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/source/abstract/halaqoh_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/halaqoh_repository.dart';

class HalaqohRepositoryImpl implements HalaqohRepository {
  final HalaqohRemoteDataSource _remote;
  final MasterDataLocalDataSource _local;

  HalaqohRepositoryImpl(this._remote, this._local);

  @override
  Stream<List<HalaqohModel>> watchAll() {
    return _remote.watchAll().map((list) {
      unawaited(_local.cacheHalaqoh(list));
      return list;
    });
  }

  @override
  Stream<List<HalaqohModel>> watchByGuruId(String guruId) {
    return _remote.watchByGuruId(guruId).map((list) {
      unawaited(_local.cacheHalaqoh(list));
      return list;
    });
  }

  @override
  Stream<List<HalaqohModel>> watchBySantriId(String santriId) {
    return _remote.watchBySantriId(santriId).map((list) {
      unawaited(_local.cacheHalaqoh(list));
      return list;
    });
  }

  @override
  Future<Either<String, List<HalaqohModel>>> getAll() async {
    try {
      final list = await _remote.getAll();
      await _local.cacheHalaqoh(list);
      return Right(list);
    } catch (e) {
      final cached = _local.getAllHalaqoh();
      if (cached.isNotEmpty) return Right(cached);
      return Left('Gagal memuat data halaqoh: $e');
    }
  }

  @override
  Future<Either<String, HalaqohModel>> getById(String id) async {
    try {
      final model = await _remote.getById(id);
      if (model == null) return const Left('Halaqoh tidak ditemukan');
      return Right(model);
    } catch (e) {
      return Left('Gagal memuat halaqoh: $e');
    }
  }
}
