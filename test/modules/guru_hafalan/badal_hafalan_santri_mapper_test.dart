import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/datasources/remote/mapper/hafalan_santri_mapper.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/models/hafalan_santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/remote/mapper/guru_mapper.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';

// ignore: subtype_of_sealed_class
class MockDocumentSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

void main() {
  group('HafalanSantriMapper - Badal support', () {
    final now = DateTime(2026, 11, 23);

    test('toFirestore includes badal fields when isBadal is true', () {
      final model = HafalanSantriModel(
        id: 'hafalan-1',
        santriId: 'santri-1',
        guruId: 'guru-target-1',
        halaqohId: 'halaqoh-1',
        tanggalSetoran: now,
        jenis: 'Ziyadah',
        surahId: 1,
        surahName: 'Al-Fatihah',
        ayatMulai: 1,
        ayatSelesai: 7,
        juz: 1,
        nilaiKelancaran: 90,
        nilaiTajwid: 90,
        createdAt: now,
        isBadal: true,
        badalGuruId: 'badal-doc-99',
        badalGuruNama: 'Ustadz Badaludin',
      );

      final map = HafalanSantriMapper.toFirestore(model);

      expect(map['isBadal'], true);
      expect(map['badalGuruId'], 'badal-doc-99');
      expect(map['badalGuruNama'], 'Ustadz Badaludin');
      expect(map['guruId'], 'guru-target-1');
    });

    test('fromFirestore correctly parses badal fields', () {
      final mockDoc = MockDocumentSnapshot();
      when(() => mockDoc.id).thenReturn('hafalan-123');
      when(() => mockDoc.data()).thenReturn({
        'santriId': 'santri-1',
        'guruId': 'guru-target-1',
        'halaqohId': 'halaqoh-1',
        'tanggalSetoran': Timestamp.fromDate(now),
        'jenis': 'Murajaah',
        'surahId': 2,
        'surahName': 'Al-Baqarah',
        'ayatMulai': 1,
        'ayatSelesai': 20,
        'juz': 1,
        'nilaiKelancaran': 85,
        'nilaiTajwid': 85,
        'createdAt': Timestamp.fromDate(now),
        'isBadal': true,
        'badalGuruId': 'badal-doc-99',
        'badalGuruNama': 'Ustadz Badaludin',
      });

      final model = HafalanSantriMapper.fromFirestore(mockDoc);

      expect(model.id, 'hafalan-123');
      expect(model.isBadal, true);
      expect(model.badalGuruId, 'badal-doc-99');
      expect(model.badalGuruNama, 'Ustadz Badaludin');
      expect(model.guruId, 'guru-target-1');
    });

    test('fromFirestore backward compatibility: defaults isBadal to false when absent', () {
      final mockDoc = MockDocumentSnapshot();
      when(() => mockDoc.id).thenReturn('hafalan-legacy');
      when(() => mockDoc.data()).thenReturn({
        'santriId': 'santri-1',
        'guruId': 'guru-target-1',
        'halaqohId': 'halaqoh-1',
        'tanggalSetoran': Timestamp.fromDate(now),
        'jenis': 'Ziyadah',
        'surahId': 114,
        'surahName': 'An-Nas',
        'ayatMulai': 1,
        'ayatSelesai': 6,
        'juz': 30,
        'nilaiKelancaran': 95,
        'nilaiTajwid': 95,
        'createdAt': Timestamp.fromDate(now),
      });

      final model = HafalanSantriMapper.fromFirestore(mockDoc);

      expect(model.isBadal, false);
      expect(model.badalGuruId, isNull);
      expect(model.badalGuruNama, isNull);
    });
  });

  group('GuruMapper - Badal support', () {
    final now = DateTime(2026, 11, 23);

    test('toFirestore and fromFirestore serialize and deserialize isBadal and parentGuruId', () {
      final guru = GuruModel(
        id: 'badal-1',
        nip: '554202601011B',
        nama: 'Ustadz Badal - Badal',
        program: 'R',
        isBadal: true,
        parentGuruId: 'guru-parent-1',
        createdAt: now,
        updatedAt: now,
      );

      final map = GuruMapper.toFirestore(guru);
      expect(map['isBadal'], true);
      expect(map['parentGuruId'], 'guru-parent-1');

      final mockDoc = MockDocumentSnapshot();
      when(() => mockDoc.id).thenReturn('badal-1');
      when(() => mockDoc.data()).thenReturn({
        'nip': '554202601011B',
        'nama': 'Ustadz Badal - Badal',
        'program': 'R',
        'isBadal': true,
        'parentGuruId': 'guru-parent-1',
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final parsed = GuruMapper.fromFirestore(mockDoc);
      expect(parsed.isBadal, true);
      expect(parsed.parentGuruId, 'guru-parent-1');
    });
  });
}
