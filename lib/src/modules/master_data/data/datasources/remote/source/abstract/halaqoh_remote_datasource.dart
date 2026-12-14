import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';

/// Abstract interface for Halaqoh remote data operations.
abstract class HalaqohRemoteDataSource {
  /// Real-time stream of all halaqoh documents.
  Stream<List<HalaqohModel>> watchAll();

  /// Real-time stream of halaqoh documents assigned to [guruId].
  Stream<List<HalaqohModel>> watchByGuruId(String guruId);

  /// Real-time stream of halaqoh documents containing [santriId] in `santriIds`.
  Stream<List<HalaqohModel>> watchBySantriId(String santriId);

  /// Fetch all halaqoh documents once.
  Future<List<HalaqohModel>> getAll();

  /// Fetch a single halaqoh by document ID.
  Future<HalaqohModel?> getById(String id);
}
