import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';

/// Abstract interface for Santri remote data operations.
abstract class SantriRemoteDataSource {
  /// Real-time stream of all santri documents.
  Stream<List<SantriModel>> watchAll();

  /// Fetch all santri documents once.
  Future<List<SantriModel>> getAll();

  /// Fetch a single santri by document ID.
  Future<SantriModel?> getById(String id);

  /// Fetch a single santri by NIS.
  Future<SantriModel?> getByNis(String nis);

  /// Fetch santri filtered by kelas and/or program.
  Future<List<SantriModel>> getByFilter({String? kelas, String? program});

  /// Update an existing santri (used for self-profile updates).
  Future<void> update(SantriModel model);
}
