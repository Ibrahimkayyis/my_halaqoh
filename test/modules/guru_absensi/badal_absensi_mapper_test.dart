import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/data/datasources/remote/mapper/absensi_mapper.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/domain/models/absensi_model.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/domain/models/absensi_record_entry.dart';

// ignore: subtype_of_sealed_class
class MockDocumentSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

void main() {
  group('AbsensiMapper - Badal support', () {
    final now = DateTime(2026, 11, 23);

    test('toFirestore includes badal fields when isBadal is true', () {
      final model = AbsensiModel(
        id: 'absensi-1',
        halaqohId: 'halaqoh-1',
        guruId: 'guru-target-1',
        tanggal: now,
        sesi: 'shubuh',
        records: [
          const AbsensiRecordEntry(
            santriId: 'santri-1',
            nis: '1001',
            nama: 'Santri A',
            status: 'hadir',
          ),
        ],
        isBadal: true,
        badalGuruId: 'badal-doc-99',
        badalGuruNama: 'Ustadz Badaludin',
        createdAt: now,
        updatedAt: now,
      );

      final map = AbsensiMapper.toFirestore(model);

      expect(map['isBadal'], true);
      expect(map['badalGuruId'], 'badal-doc-99');
      expect(map['badalGuruNama'], 'Ustadz Badaludin');
      expect(map['guruId'], 'guru-target-1');
      expect(map['halaqohId'], 'halaqoh-1');
    });

    test('fromFirestore correctly parses badal fields', () {
      final mockDoc = MockDocumentSnapshot();
      when(() => mockDoc.id).thenReturn('absensi-123');
      when(() => mockDoc.data()).thenReturn({
        'halaqohId': 'halaqoh-1',
        'guruId': 'guru-target-1',
        'tanggal': Timestamp.fromDate(now),
        'sesi': 'maghrib',
        'records': [
          {
            'santriId': 'santri-1',
            'nis': '1001',
            'nama': 'Santri A',
            'status': 'hadir',
          }
        ],
        'isBadal': true,
        'badalGuruId': 'badal-doc-99',
        'badalGuruNama': 'Ustadz Badaludin',
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final model = AbsensiMapper.fromFirestore(mockDoc);

      expect(model.id, 'absensi-123');
      expect(model.isBadal, true);
      expect(model.badalGuruId, 'badal-doc-99');
      expect(model.badalGuruNama, 'Ustadz Badaludin');
      expect(model.guruId, 'guru-target-1');
    });

    test('fromFirestore backward compatibility: defaults isBadal to false when absent', () {
      final mockDoc = MockDocumentSnapshot();
      when(() => mockDoc.id).thenReturn('absensi-legacy');
      when(() => mockDoc.data()).thenReturn({
        'halaqohId': 'halaqoh-1',
        'guruId': 'guru-target-1',
        'tanggal': Timestamp.fromDate(now),
        'sesi': 'ashar',
        'records': [],
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final model = AbsensiMapper.fromFirestore(mockDoc);

      expect(model.isBadal, false);
      expect(model.badalGuruId, isNull);
      expect(model.badalGuruNama, isNull);
    });
  });
}
