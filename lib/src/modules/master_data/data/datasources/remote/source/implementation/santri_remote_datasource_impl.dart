import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/mapper/santri_mapper.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/source/abstract/santri_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';

class SantriRemoteDataSourceImpl implements SantriRemoteDataSource {
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection('santri');

  SantriRemoteDataSourceImpl(this._firestore);

  @override
  Stream<List<SantriModel>> watchAll() {
    return _col.orderBy('nama').snapshots().map(
          (snap) => snap.docs.map(SantriMapper.fromFirestore).toList(),
        );
  }

  @override
  Stream<List<SantriModel>> watchById(String id) {
    return _col.doc(id).snapshots().map((doc) {
      if (!doc.exists) return const <SantriModel>[];
      return [SantriMapper.fromFirestore(doc)];
    });
  }

  @override
  Stream<List<SantriModel>> watchByHalaqohId(String halaqohId) {
    return _col.where('halaqohId', isEqualTo: halaqohId).snapshots().map((snap) {
      final list = snap.docs.map(SantriMapper.fromFirestore).toList();
      list.sort((a, b) => a.nama.compareTo(b.nama));
      return list;
    });
  }

  @override
  Stream<List<SantriModel>> watchByIds(List<String> ids) {
    final uniqueIds = ids.where((id) => id.isNotEmpty).toSet().toList();
    if (uniqueIds.isEmpty) {
      return Stream.value(const <SantriModel>[]);
    }

    // Fast path (99% of halaqohs have <= 30 santri): single whereIn query.
    const maxWhereIn = 30;
    if (uniqueIds.length <= maxWhereIn) {
      return _col
          .where(FieldPath.documentId, whereIn: uniqueIds)
          .snapshots()
          .map((snap) {
        final list = snap.docs.map(SantriMapper.fromFirestore).toList();
        list.sort((a, b) => a.nama.compareTo(b.nama));
        return list;
      });
    }

    // Chunked path for large halaqohs (> 30 santri): combine streams safely.
    final chunks = <List<String>>[];
    for (var i = 0; i < uniqueIds.length; i += maxWhereIn) {
      final end = (i + maxWhereIn < uniqueIds.length)
          ? i + maxWhereIn
          : uniqueIds.length;
      chunks.add(uniqueIds.sublist(i, end));
    }

    late StreamController<List<SantriModel>> controller;
    final subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    final chunkResults = List<List<SantriModel>?>.filled(chunks.length, null);

    void emitMerged() {
      if (controller.isClosed) return;
      final merged = <String, SantriModel>{};
      for (final chunk in chunkResults) {
        if (chunk == null) continue;
        for (final s in chunk) {
          merged[s.id] = s;
        }
      }
      final list = merged.values.toList()
        ..sort((a, b) => a.nama.compareTo(b.nama));
      controller.add(list);
    }

    controller = StreamController<List<SantriModel>>(
      onListen: () {
        for (var i = 0; i < chunks.length; i++) {
          final chunkIndex = i;
          final sub = _col
              .where(FieldPath.documentId, whereIn: chunks[chunkIndex])
              .snapshots()
              .listen(
            (snap) {
              chunkResults[chunkIndex] =
                  snap.docs.map(SantriMapper.fromFirestore).toList();
              emitMerged();
            },
            onError: (Object err, StackTrace st) {
              if (!controller.isClosed) {
                controller.addError(err, st);
              }
            },
          );
          subs.add(sub);
        }
      },
      onCancel: () async {
        for (final sub in subs) {
          await sub.cancel();
        }
        subs.clear();
      },
    );

    return controller.stream;
  }

  @override
  Future<List<SantriModel>> getAll() async {
    final snap = await _col.orderBy('nama').get();
    return snap.docs.map(SantriMapper.fromFirestore).toList();
  }

  @override
  Future<SantriModel?> getById(String id) async {
    final doc = await _col.doc(id).get();
    if (!doc.exists) return null;
    return SantriMapper.fromFirestore(doc);
  }

  @override
  Future<SantriModel?> getByNis(String nis) async {
    final snap = await _col.where('nis', isEqualTo: nis).limit(1).get();
    if (snap.docs.isEmpty) return null;
    return SantriMapper.fromFirestore(snap.docs.first);
  }

  @override
  Future<List<SantriModel>> getByFilter({String? kelas, String? program}) async {
    Query<Map<String, dynamic>> query = _col;
    if (kelas != null) query = query.where('kelas', isEqualTo: kelas);
    if (program != null) query = query.where('program', isEqualTo: program);
    final snap = await query.orderBy('nama').get();
    return snap.docs.map(SantriMapper.fromFirestore).toList();
  }

  @override
  Future<void> update(SantriModel model) async {
    await _col.doc(model.id).update(SantriMapper.toFirestore(model));
  }
}
