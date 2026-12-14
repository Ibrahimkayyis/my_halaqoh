import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/datasources/local/hafalan_santri_local_data_source.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/models/hafalan_santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/local/hive_adapters.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/local/master_data_local_datasource.dart';

void main() {
  late Directory tempDir;
  late HafalanSantriLocalDataSource localDs;
  late MasterDataLocalDataSource masterDs;

  HafalanSantriModel makeRecord({
    String id = 'h-1',
    String santriId = 'santri-1',
    String jenis = 'Ziyadah',
    bool isSynced = false,
    DateTime? tanggalSetoran,
  }) {
    final now = tanggalSetoran ?? DateTime(2026, 5, 10, 8, 0);
    return HafalanSantriModel(
      id: id,
      santriId: santriId,
      guruId: 'guru-1',
      halaqohId: 'halaqoh-1',
      tanggalSetoran: now,
      jenis: jenis,
      surahId: 78,
      surahName: 'An-Naba',
      ayatMulai: 1,
      ayatSelesai: 10,
      juz: 30,
      nilaiKelancaran: 90,
      nilaiTajwid: 85,
      createdAt: now,
      isSynced: isSynced,
    );
  }

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('hive_hafalan_reopen_test_');
    Hive.init(tempDir.path);
    registerMasterDataAdapters();
  });

  setUp(() async {
    masterDs = MasterDataLocalDataSource();
    localDs = HafalanSantriLocalDataSource();
    await masterDs.init();
  });

  tearDownAll(() async {
    try {
      await Hive.close();
    } catch (_) {}
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('HafalanSantriLocalDataSource — Hive.deleteFromDisk recovery', () {
    test('putAll, put, markAsSynced, delete recover cleanly after deleteFromDisk',
        () async {
      // Simulate logout / rejected login wiping and closing all Hive boxes
      await Hive.deleteFromDisk();
      expect(Hive.isBoxOpen(MasterDataBoxNames.hafalanSantri), isFalse);

      // Must NOT throw HiveError: Box not found
      final rec1 = makeRecord(id: 'rec-1', isSynced: false);
      final rec2 = makeRecord(id: 'rec-2', isSynced: false);
      await localDs.putAll([rec1, rec2]);

      expect(Hive.isBoxOpen(MasterDataBoxNames.hafalanSantri), isTrue);
      expect(localDs.getAllHafalanBySantriId('santri-1').length, 2);

      // Verify markAsSynced, put, delete also work after box close
      await Hive.box<HafalanSantriModel>(MasterDataBoxNames.hafalanSantri)
          .close();
      await localDs.markAsSynced('rec-1');
      expect(
        localDs
            .getAllHafalanBySantriId('santri-1')
            .firstWhere((r) => r.id == 'rec-1')
            .isSynced,
        isTrue,
      );

      await Hive.box<HafalanSantriModel>(MasterDataBoxNames.hafalanSantri)
          .close();
      await localDs.put(makeRecord(id: 'rec-3', isSynced: true));
      expect(localDs.getAllHafalanBySantriId('santri-1').length, 3);

      await Hive.box<HafalanSantriModel>(MasterDataBoxNames.hafalanSantri)
          .close();
      await localDs.delete('rec-3');
      expect(localDs.getAllHafalanBySantriId('santri-1').length, 2);
    });

    test('watch streams auto-reopen closed box and emit new writes', () async {
      await Hive.deleteFromDisk();
      expect(Hive.isBoxOpen(MasterDataBoxNames.hafalanSantri), isFalse);

      final monthEvents = <List<HafalanSantriModel>>[];
      final ziyadahEvents = <List<HafalanSantriModel>>[];
      var anyChangeCount = 0;

      final sub1 = localDs
          .watchHafalanBySantriId('santri-1', 5, 2026)
          .listen(monthEvents.add);
      final sub2 = localDs
          .watchAllZiyadahBySantriId('santri-1')
          .listen(ziyadahEvents.add);
      final sub3 = localDs.watchAnyChanges().listen((_) => anyChangeCount++);

      // Give async box reopen time to attach
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(Hive.isBoxOpen(MasterDataBoxNames.hafalanSantri), isTrue);

      // Write a new record — all 3 watchers should emit
      await localDs.putAll([makeRecord(id: 'rec-stream-1', isSynced: true)]);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(monthEvents.last.length, 1);
      expect(monthEvents.last.first.id, 'rec-stream-1');
      expect(ziyadahEvents.last.length, 1);
      expect(anyChangeCount, greaterThanOrEqualTo(2));

      await sub1.cancel();
      await sub2.cancel();
      await sub3.cancel();
    });

    test('MasterDataLocalDataSource.init() reopens all 5 boxes after deleteFromDisk',
        () async {
      await Hive.deleteFromDisk();
      expect(Hive.isBoxOpen(MasterDataBoxNames.hafalanSantri), isFalse);

      await masterDs.init();

      expect(Hive.isBoxOpen(MasterDataBoxNames.guru), isTrue);
      expect(Hive.isBoxOpen(MasterDataBoxNames.santri), isTrue);
      expect(Hive.isBoxOpen(MasterDataBoxNames.halaqoh), isTrue);
      expect(Hive.isBoxOpen(MasterDataBoxNames.targetHafalan), isTrue);
      expect(Hive.isBoxOpen(MasterDataBoxNames.hafalanSantri), isTrue);
    });

    test('putAllIfChanged skips identical or notifiedAt-only records and deleteAll removes batch',
        () async {
      final rec1 = makeRecord(id: 'same-1', isSynced: true);
      final rec2 = makeRecord(id: 'same-2', isSynced: true);

      final firstWrite = await localDs.putAllIfChanged([rec1, rec2]);
      expect(firstWrite, isTrue);

      // Same content with only notifiedAt added should NOT trigger a Hive write
      final withNotifiedAt = rec1.copyWith(notifiedAt: DateTime(2026, 5, 10, 8, 5));
      final secondWrite = await localDs.putAllIfChanged([withNotifiedAt, rec2]);
      expect(secondWrite, isFalse);

      // Actual score change SHOULD trigger a Hive write
      final updatedScore = rec1.copyWith(nilaiKelancaran: 98);
      final thirdWrite = await localDs.putAllIfChanged([updatedScore]);
      expect(thirdWrite, isTrue);

      // Batch delete removes both records at once
      await localDs.deleteAll(['same-1', 'same-2']);
      expect(localDs.getAllHafalanBySantriId('santri-1'), isEmpty);
    });
  });
}
