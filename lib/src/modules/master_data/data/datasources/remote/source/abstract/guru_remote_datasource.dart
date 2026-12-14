import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';

/// Abstract interface for Guru remote data operations.
abstract class GuruRemoteDataSource {
  /// Real-time stream of all guru documents.
  Stream<List<GuruModel>> watchAll();

  /// Real-time stream of a single guru document (1 doc read for non-badal guru).
  Stream<List<GuruModel>> watchById(String id);

  /// Fetch all guru documents once.
  Future<List<GuruModel>> getAll();

  /// Fetch a single guru by document ID.
  Future<GuruModel?> getById(String id);

  /// Fetch a single guru by NIP.
  Future<GuruModel?> getByNip(String nip);

  /// Update an existing guru (used for self-profile updates).
  Future<void> update(GuruModel model);
}
