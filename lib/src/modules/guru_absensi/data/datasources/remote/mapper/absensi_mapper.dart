import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../domain/models/absensi_model.dart';
import '../../../../domain/models/absensi_record_entry.dart';

/// Maps between Firestore documents and [AbsensiModel].
class AbsensiMapper {
  const AbsensiMapper._();

  /// Normalizes legacy status values to the current simplified set.
  ///
  /// Historical Firestore documents may contain 'hadir_barcode', 'hadir_manual',
  /// or 'terlambat' which are all treated as 'hadir' after the attendance
  /// status refactor. This ensures backward compatibility without DB migration.
  static String _normalizeStatus(String raw) {
    switch (raw) {
      case 'hadir_barcode':
      case 'hadir_manual':
      case 'terlambat':
        return 'hadir';
      default:
        return raw;
    }
  }

  static AbsensiModel fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data()!;
    final recordsList = (data['records'] as List<dynamic>?) ?? [];
    final records = <AbsensiRecordEntry>[];
    for (final r in recordsList) {
      if (r is! Map) continue;
      final santriId = r['santriId'];
      final nis = r['nis'];
      final nama = r['nama'];
      final status = r['status'];
      if (santriId is! String ||
          nis is! String ||
          nama is! String ||
          status is! String) {
        continue;
      }
      records.add(
        AbsensiRecordEntry(
          santriId: santriId,
          nis: nis,
          nama: nama,
          status: _normalizeStatus(status),
        ),
      );
    }

    return AbsensiModel(
      id: doc.id,
      halaqohId: data['halaqohId'] as String,
      guruId: data['guruId'] as String,
      tanggal: (data['tanggal'] as Timestamp).toDate(),
      sesi: data['sesi'] as String,
      records: records,
      isSynced: true,
      isBadal: data['isBadal'] as bool? ?? false,
      badalGuruId: data['badalGuruId'] as String?,
      badalGuruNama: data['badalGuruNama'] as String?,
      createdAt: (data['createdAt'] as Timestamp).toDate(),
      updatedAt: (data['updatedAt'] as Timestamp).toDate(),
      // CRITICAL: notifiedAt is a Firestore Timestamp set by Cloud Function.
      // Must be explicitly cast — json_serializable cannot handle Timestamp
      // automatically and will throw a type-casting crash otherwise.
      notifiedAt: (data['notifiedAt'] as Timestamp?)?.toDate(),
    );
  }

  static Map<String, dynamic> toFirestore(AbsensiModel model) {
    // NOTE: `notifiedAt` is intentionally EXCLUDED from this map.
    // It is a server-only field written exclusively by the Cloud Function
    // after dispatching FCM messages. Writing it from the client would
    // corrupt the deduplication logic in sendAbsensiNotification.
    return {
      'halaqohId': model.halaqohId,
      'guruId': model.guruId,
      'tanggal': Timestamp.fromDate(model.tanggal),
      'sesi': model.sesi,
      'records': model.records
          .map((r) => {
                'santriId': r.santriId,
                'nis': r.nis,
                'nama': r.nama,
                'status': r.status,
              })
          .toList(),
      'isSynced': true,
      'isBadal': model.isBadal,
      if (model.badalGuruId != null) 'badalGuruId': model.badalGuruId,
      if (model.badalGuruNama != null) 'badalGuruNama': model.badalGuruNama,
      'createdAt': Timestamp.fromDate(model.createdAt),
      'updatedAt': Timestamp.fromDate(model.updatedAt),
    };
  }
}

