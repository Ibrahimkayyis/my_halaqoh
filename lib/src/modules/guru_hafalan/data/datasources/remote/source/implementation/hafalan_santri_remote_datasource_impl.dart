import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../../domain/models/hafalan_santri_model.dart';
import '../abstract/hafalan_santri_remote_datasource.dart';
import '../../mapper/hafalan_santri_mapper.dart';

class HafalanSantriRemoteDataSourceImpl implements HafalanSantriRemoteDataSource {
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
  Future<void> delete(String id) async {
    await _collection.doc(id).delete();
  }
}

