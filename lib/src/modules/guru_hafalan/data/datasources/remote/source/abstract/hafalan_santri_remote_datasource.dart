import '../../../../../domain/models/hafalan_santri_model.dart';

/// Delta payload emitted by Firestore `docChanges` for a halaqoh stream.
class HafalanRemoteDelta {
  final List<HafalanSantriModel> upserted;
  final List<String> removedIds;

  const HafalanRemoteDelta({
    required this.upserted,
    required this.removedIds,
  });

  bool get isEmpty => upserted.isEmpty && removedIds.isEmpty;
}

abstract class HafalanSantriRemoteDataSource {
  /// Add or update a hafalan record in Firestore.
  Future<HafalanSantriModel> put(HafalanSantriModel model);

  /// Add or update multiple hafalan records in Firestore using chunked WriteBatch.
  Future<List<HafalanSantriModel>> putAll(List<HafalanSantriModel> models);

  /// Fetch ALL hafalan records for a specific santri from Firestore.
  /// Used to seed the local Hive cache after a fresh install / Hive wipe.
  Future<List<HafalanSantriModel>> fetchBySantriId(String santriId);

  /// Fetch ALL hafalan records for a specific halaqoh from Firestore in one shot.
  Future<List<HafalanSantriModel>> fetchByHalaqoh(String halaqohId);

  /// Watch hafalan records for a specific halaqoh in Firestore.
  Stream<List<HafalanSantriModel>> watchByHalaqoh(String halaqohId);

  /// Watch incremental `docChanges` deltas for a specific halaqoh in Firestore.
  /// Avoids O(M) deserialization & Hive re-writes on every document mutation.
  /// When [since] is provided, restricts the stream to documents with
  /// `createdAt >= since` (requires composite index `halaqohId ASC, createdAt ASC`).
  Stream<HafalanRemoteDelta> watchByHalaqohChanges(
    String halaqohId, {
    DateTime? since,
  });

  /// Delete a hafalan record in Firestore.
  Future<void> delete(String id);

  /// Delete multiple hafalan records in Firestore using chunked WriteBatch.
  Future<void> deleteAll(List<String> ids);

  /// Atomically delete [deleteIds] and upsert [upsertModels] via chunked WriteBatch.
  Future<List<HafalanSantriModel>> replaceBatch({
    required List<String> deleteIds,
    required List<HafalanSantriModel> upsertModels,
  });
}

