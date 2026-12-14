import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/local/master_data_local_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/source/abstract/target_hafalan_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/target_hafalan_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/target_hafalan_repository.dart';

class TargetHafalanRepositoryImpl implements TargetHafalanRepository {
  final TargetHafalanRemoteDataSource _remote;
  final MasterDataLocalDataSource _local;

  TargetHafalanRepositoryImpl(this._remote, this._local);

  @override
  Stream<List<TargetHafalanModel>> watchAll() async* {
    // 1. Emit cached data immediately if available (offline-first initial seed)
    final cached = _local.getAllTargetHafalan();
    if (cached.isNotEmpty) {
      yield cached;
    }

    // 2. Stream updates from remote, maintaining cache
    try {
      await for (final list in _remote.watchAll()) {
        unawaited(_local.cacheTargetHafalan(list));
        yield list;
      }
    } catch (e) {
      final fallback = _local.getAllTargetHafalan();
      if (fallback.isNotEmpty) {
        yield fallback;
      } else if (e is FirebaseException && e.code == 'permission-denied') {
        // Ignore transient permission-denied fired while signing out / evicting session.
        var isSignedOut = false;
        try {
          isSignedOut = FirebaseAuth.instance.currentUser == null;
        } catch (_) {}
        if (!isSignedOut) {
          rethrow;
        }
      } else {
        rethrow;
      }
    }
  }

  @override
  Future<Either<String, List<TargetHafalanModel>>> getAll() async {
    try {
      final list = await _remote.getAll();
      await _local.cacheTargetHafalan(list);
      return Right(list);
    } catch (e) {
      final cached = _local.getAllTargetHafalan();
      if (cached.isNotEmpty) return Right(cached);
      return Left('Gagal memuat target hafalan: $e');
    }
  }

  @override
  Future<Either<String, TargetHafalanModel>> getByKelasProgram(
      String kelas, String program) async {
    try {
      final model = await _remote.getByKelasProgram(kelas, program);
      if (model == null) return const Left('Target hafalan tidak ditemukan');
      return Right(model);
    } catch (e) {
      final cached = _local.getAllTargetHafalan();
      final found = cached.where((t) => t.kelas == kelas && t.program == program).firstOrNull;
      if (found != null) return Right(found);
      return Left('Gagal memuat target hafalan: $e');
    }
  }
}
