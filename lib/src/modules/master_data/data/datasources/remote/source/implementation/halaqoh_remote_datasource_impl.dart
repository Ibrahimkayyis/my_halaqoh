import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/mapper/halaqoh_mapper.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/source/abstract/halaqoh_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';

class HalaqohRemoteDataSourceImpl implements HalaqohRemoteDataSource {
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection('halaqoh');

  HalaqohRemoteDataSourceImpl(this._firestore);

  @override
  Stream<List<HalaqohModel>> watchAll() {
    return _col.orderBy('nama').snapshots().map(
          (snap) => snap.docs.map(HalaqohMapper.fromFirestore).toList(),
        );
  }

  @override
  Future<List<HalaqohModel>> getAll() async {
    final snap = await _col.orderBy('nama').get();
    return snap.docs.map(HalaqohMapper.fromFirestore).toList();
  }

  @override
  Future<HalaqohModel?> getById(String id) async {
    final doc = await _col.doc(id).get();
    if (!doc.exists) return null;
    return HalaqohMapper.fromFirestore(doc);
  }
}
