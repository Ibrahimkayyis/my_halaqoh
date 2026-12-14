import 'package:dartz/dartz.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';

abstract class GuruRepository {
  Stream<List<GuruModel>> watchAll();
  Stream<List<GuruModel>> watchById(String id);
  Future<Either<String, List<GuruModel>>> getAll();
  Future<Either<String, GuruModel>> getById(String id);
  Future<Either<String, void>> update(GuruModel model);
}
