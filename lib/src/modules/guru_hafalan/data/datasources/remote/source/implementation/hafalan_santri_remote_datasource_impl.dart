import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../../domain/models/hafalan_santri_model.dart';
import '../abstract/hafalan_santri_remote_datasource.dart';
import '../../mapper/hafalan_santri_mapper.dart';

class HafalanSantriRemoteDataSourceImpl implements HafalanSantriRemoteDataSource {
  static const int _maxBatchOps = 450;

  final FirebaseFirestore _firestore;

  HafalanSantriRemoteDataSourceImpl(this._firestore);

  CollectionReference get _collection => _firestore.collection('hafalan_santri');

  @override
  Future<HafalanSantriModel> put(HafalanSantriModel model) async {
    final docRef = _collection.doc(model.id);
    await docRef.set(
      HafalanSantriMapper.toFirestore(model),
      SetOptions(merge: true),
    );
    return model.copyWith(isSynced: true);
  }

  @override
  Future<List<HafalanSantriModel>> putAll(List<HafalanSantriModel> models) async {
    if (models.isEmpty) return const [];
    for (int i = 0; i < models.length; i += _maxBatchOps) {
      final end = (i + _maxBatchOps < models.length) ? i + _maxBatchOps : models.length;
      final batch = _firestore.batch();
      for (int j = i; j < end; j++) {
        final model = models[j];
        batch.set(
          _collection.doc(model.id),
          HafalanSantriMapper.toFirestore(model),
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    }
    return models.map((m) => m.copyWith(isSynced: true)).toList();
  }

  @override
  Future<List<HafalanSantriModel>> fetchBySantriId(String santriId) async {
    final snapshot = await _collection
        .where('santriId', isEqualTo: santriId)
        .orderBy('createdAt', descending: true)
        .get();
    return snapshot.docs
        .map((doc) => HafalanSantriMapper.fromFirestore(doc as DocumentSnapshot))
        .toList();
  }

  @override
  Future<List<HafalanSantriModel>> fetchByHalaqoh(String halaqohId) async {
    final snapshot = await _collection
        .where('halaqohId', isEqualTo: halaqohId)
        .get();
    final list = snapshot.docs
        .map((doc) => HafalanSantriMapper.fromFirestore(doc as DocumentSnapshot))
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Stream<List<HafalanSantriModel>> watchByHalaqoh(String halaqohId) {
    return _collection
        .where('halaqohId', isEqualTo: halaqohId)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((doc) => HafalanSantriMapper.fromFirestore(doc as DocumentSnapshot))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Stream<HafalanRemoteDelta> watchByHalaqohChanges(
    String halaqohId, {
    DateTime? since,
  }) {
    Query query = _collection.where('halaqohId', isEqualTo: halaqohId);
    if (since != null) {
      query = query.where(
        'createdAt',
        isGreaterThanOrEqualTo: Timestamp.fromDate(since),
      );
    }
    return query
        .snapshots()
        .where((snap) => !snap.metadata.hasPendingWrites)
        .map((snap) {
      final upserted = <HafalanSantriModel>[];
      final removedIds = <String>[];
      for (final change in snap.docChanges) {
        if (change.type == DocumentChangeType.removed) {
          removedIds.add(change.doc.id);
        } else {
          upserted.add(HafalanSantriMapper.fromFirestore(change.doc));
        }
      }
      return HafalanRemoteDelta(upserted: upserted, removedIds: removedIds);
    }).where((delta) => !delta.isEmpty);
  }

  @override
  Future<void> delete(String id) async {
    await _collection.doc(id).delete();
  }

  @override
  Future<void> deleteAll(List<String> ids) async {
    if (ids.isEmpty) return;
    for (int i = 0; i < ids.length; i += _maxBatchOps) {
      final end = (i + _maxBatchOps < ids.length) ? i + _maxBatchOps : ids.length;
      final batch = _firestore.batch();
      for (int j = i; j < end; j++) {
        batch.delete(_collection.doc(ids[j]));
      }
      await batch.commit();
    }
  }

  @override
  Future<List<HafalanSantriModel>> replaceBatch({
    required List<String> deleteIds,
    required List<HafalanSantriModel> upsertModels,
  }) async {
    if (deleteIds.isEmpty && upsertModels.isEmpty) return const [];
    // Combine operations into chunked WriteBatches (<= 450 ops per commit)
    final totalOps = deleteIds.length + upsertModels.length;
    if (totalOps <= _maxBatchOps) {
      final batch = _firestore.batch();
      for (final id in deleteIds) {
        batch.delete(_collection.doc(id));
      }
      for (final model in upsertModels) {
        batch.set(
          _collection.doc(model.id),
          HafalanSantriMapper.toFirestore(model),
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    } else {
      await deleteAll(deleteIds);
      await putAll(upsertModels);
    }
    return upsertModels.map((m) => m.copyWith(isSynced: true)).toList();
  }
}

