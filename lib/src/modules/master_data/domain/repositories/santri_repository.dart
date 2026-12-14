import 'package:dartz/dartz.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';

abstract class SantriRepository {
  Stream<List<SantriModel>> watchAll();
  Stream<List<SantriModel>> watchById(String id);
  Stream<List<SantriModel>> watchByHalaqohId(String halaqohId);
  Stream<List<SantriModel>> watchByIds(List<String> ids);
  Future<Either<String, List<SantriModel>>> getAll();
  Future<Either<String, SantriModel>> getById(String id);
  Future<Either<String, List<SantriModel>>> getByFilter({String? kelas, String? program});
  Future<Either<String, void>> update(SantriModel model);
}
