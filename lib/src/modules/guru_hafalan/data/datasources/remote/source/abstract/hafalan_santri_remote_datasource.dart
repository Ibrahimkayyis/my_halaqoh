import '../../../../../domain/models/hafalan_santri_model.dart';

abstract class HafalanSantriRemoteDataSource {
  /// Add or update a hafalan record in Firestore.
  Future<HafalanSantriModel> put(HafalanSantriModel model);

  /// Fetch ALL hafalan records for a specific santri from Firestore.
  /// Used to seed the local Hive cache after a fresh install / Hive wipe.
  Future<List<HafalanSantriModel>> fetchBySantriId(String santriId);

  /// Fetch ALL hafalan records for a specific halaqoh from Firestore in one shot.
  Future<List<HafalanSantriModel>> fetchByHalaqoh(String halaqohId);

  /// Watch hafalan records for a specific halaqoh in Firestore.
  Stream<List<HafalanSantriModel>> watchByHalaqoh(String halaqohId);

  /// Delete a hafalan record in Firestore.
  Future<void> delete(String id);
}

