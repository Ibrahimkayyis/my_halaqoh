import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/core/services/activity_log_service.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/datasources/local/hafalan_santri_local_data_source.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/datasources/remote/source/abstract/hafalan_santri_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/repositories_impl/hafalan_santri_repository_impl.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/models/hafalan_santri_model.dart';

class MockHafalanLocalDataSource extends Mock
    implements HafalanSantriLocalDataSource {}

class MockHafalanRemoteDataSource extends Mock
    implements HafalanSantriRemoteDataSource {}

class MockActivityLogService extends Mock implements ActivityLogService {}

class FakeHafalanSantriModel extends Fake implements HafalanSantriModel {}

void main() {
  setUpAll(() {
    registerFallbackValue(FakeHafalanSantriModel());
  });

  late MockHafalanLocalDataSource mockLocal;
  late MockHafalanRemoteDataSource mockRemote;
  late MockActivityLogService mockActivityLog;
  late HafalanSantriRepositoryImpl repo;

  List<HafalanSantriModel> makeBulkRecords(int count, {String prefix = 'rec'}) {
    final now = DateTime(2026, 12, 11, 9, 0);
    return List.generate(count, (i) {
      final surahId = 78 + (i % 37);
      return HafalanSantriModel(
        id: '${prefix}_$i',
        santriId: 'santri-1',
        guruId: 'guru-1',
        halaqohId: 'halaqoh-1',
        tanggalSetoran: now,
        jenis: 'Ziyadah',
        surahId: surahId,
        surahName: 'Surah $surahId',
        ayatMulai: 1,
        ayatSelesai: 10,
        juz: 30,
        nilaiKelancaran: 90,
        nilaiTajwid: 88,
        createdAt: now,
        isSynced: false,
      );
    });
  }

  setUp(() {
    mockLocal = MockHafalanLocalDataSource();
    mockRemote = MockHafalanRemoteDataSource();
    mockActivityLog = MockActivityLogService();

    when(() => mockLocal.putAll(any())).thenAnswer((_) async {});
    when(() => mockLocal.deleteAll(any())).thenAnswer((_) async {});
    when(() => mockLocal.markAllAsSynced(any())).thenAnswer((_) async {});
    when(() => mockLocal.putAllIfChanged(any())).thenAnswer((_) async => true);
    when(() => mockRemote.putAll(any()))
        .thenAnswer((inv) async => inv.positionalArguments.first as List<HafalanSantriModel>);
    when(() => mockRemote.deleteAll(any())).thenAnswer((_) async {});
    when(
      () => mockRemote.replaceBatch(
        deleteIds: any(named: 'deleteIds'),
        upsertModels: any(named: 'upsertModels'),
      ),
    ).thenAnswer((inv) async =>
        inv.namedArguments[#upsertModels] as List<HafalanSantriModel>);
    when(
      () => mockActivityLog.log(
        action: any(named: 'action'),
        module: any(named: 'module'),
        entityId: any(named: 'entityId'),
        entityName: any(named: 'entityName'),
        description: any(named: 'description'),
        metadata: any(named: 'metadata'),
      ),
    ).thenAnswer((_) async {});

    repo = HafalanSantriRepositoryImpl(mockLocal, mockRemote, mockActivityLog);
  });

  group('HafalanSantriRepositoryImpl — Batching & Delta Sync Performance', () {
    test('addMultipleHafalan(37 surahs) performs 1 Hive batch, 1 remote batch, and 1 activity log',
        () async {
      final records = makeBulkRecords(37);

      final result = await repo.addMultipleHafalan(records);
      await pumpEventQueue();

      expect(result.isRight(), isTrue);
      verify(() => mockLocal.putAll(any())).called(1);
      verify(() => mockRemote.putAll(any())).called(1);
      verify(() => mockLocal.markAllAsSynced(any())).called(1);
      verify(
        () => mockActivityLog.log(
          action: 'add_hafalan',
          module: 'hafalan',
          entityId: any(named: 'entityId'),
          entityName: '37 Surat',
          description: any(named: 'description'),
        ),
      ).called(1);
      verifyNever(() => mockLocal.put(any()));
    });

    test('updateSubmissionGroup performs atomic local & remote batch replace',
        () async {
      final oldRecs = makeBulkRecords(37, prefix: 'old');
      final newRecs = makeBulkRecords(37, prefix: 'new');

      final result = await repo.updateSubmissionGroup(
        oldRecords: oldRecs,
        newRecords: newRecs,
      );
      await pumpEventQueue();

      expect(result.isRight(), isTrue);
      verify(() => mockLocal.deleteAll(any())).called(1);
      verify(() => mockLocal.putAll(any())).called(1);
      verify(
        () => mockRemote.replaceBatch(
          deleteIds: any(named: 'deleteIds'),
          upsertModels: any(named: 'upsertModels'),
        ),
      ).called(1);
      verify(() => mockLocal.markAllAsSynced(any())).called(1);
      verify(
        () => mockActivityLog.log(
          action: 'update',
          module: 'hafalan',
          entityId: any(named: 'entityId'),
          description: any(named: 'description'),
        ),
      ).called(1);
    });

    test('deleteMultipleHafalan performs 1 local batch delete, 1 remote batch delete, 1 log',
        () async {
      final ids = List.generate(37, (i) => 'rec_$i');

      final result = await repo.deleteMultipleHafalan(ids);
      await pumpEventQueue();

      expect(result.isRight(), isTrue);
      verify(() => mockLocal.deleteAll(ids)).called(1);
      verify(() => mockRemote.deleteAll(ids)).called(1);
      verify(
        () => mockActivityLog.log(
          action: 'delete',
          module: 'hafalan',
          entityId: 'rec_0',
          description: any(named: 'description'),
        ),
      ).called(1);
    });

    test('watchByHalaqohFromRemote uses incremental delta stream and skips full box rewrites',
        () async {
      final deltaController = StreamController<HafalanRemoteDelta>();
      when(() => mockRemote.watchByHalaqohChanges('halaqoh-1'))
          .thenAnswer((_) => deltaController.stream);

      final emitted = <List<HafalanSantriModel>>[];
      final sub = repo.watchByHalaqohFromRemote('halaqoh-1').listen(emitted.add);

      final deltaDocs = makeBulkRecords(2, prefix: 'delta');
      deltaController.add(HafalanRemoteDelta(
        upserted: deltaDocs,
        removedIds: const ['deleted-1'],
      ));
      await pumpEventQueue();

      verify(() => mockLocal.deleteAll(['deleted-1'])).called(1);
      verify(() => mockLocal.putAllIfChanged(deltaDocs)).called(1);
      verifyNever(() => mockRemote.watchByHalaqoh(any()));
      expect(emitted.length, 1);
      expect(emitted.first.length, 2);

      await sub.cancel();
      await deltaController.close();
    });

    test('syncPendingRecords batches pending writes and blocks overlapping concurrent syncs',
        () async {
      final pending = makeBulkRecords(10, prefix: 'pend');
      final completer = Completer<List<HafalanSantriModel>>();

      when(() => mockLocal.getPendingSync()).thenReturn(pending);
      when(() => mockRemote.putAll(pending)).thenAnswer((_) => completer.future);

      final firstSync = repo.syncPendingRecords();
      final secondSync = repo.syncPendingRecords(); // should return immediately

      completer.complete(pending.map((m) => m.copyWith(isSynced: true)).toList());
      await Future.wait([firstSync, secondSync]);

      verify(() => mockRemote.putAll(pending)).called(1);
      verify(() => mockLocal.markAllAsSynced(any())).called(1);
    });
  });
}
