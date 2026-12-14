import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';

/// Abstract interface for Santri remote data operations.
abstract class SantriRemoteDataSource {
  /// Real-time stream of all santri documents.
  Stream<List<SantriModel>> watchAll();

  /// Real-time stream of a single santri document (1 doc read for Wali Santri).
  Stream<List<SantriModel>> watchById(String id);

  /// Real-time stream of santri belonging to [halaqohId] (via `halaqohId` field).
  Stream<List<SantriModel>> watchByHalaqohId(String halaqohId);

  /// Real-time stream of santri matching [ids] (chunked <= 30 per `whereIn` query),
  /// sorted by `nama` locally.
  Stream<List<SantriModel>> watchByIds(List<String> ids);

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
