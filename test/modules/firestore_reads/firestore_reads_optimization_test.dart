import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/core/services/activity_log_service.dart';
import 'package:my_halaqoh/src/core/services/sync_watermark_service.dart';
import 'package:my_halaqoh/src/modules/notifications/data/services/wali_santri_notification_service.dart';
import 'package:my_halaqoh/src/modules/notifications/domain/models/wali_santri_notification_item.dart';
import 'package:my_halaqoh/src/modules/notifications/presentation/cubits/notification_badge_cubit.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/data/datasources/local/absensi_local_datasource.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/data/datasources/remote/source/abstract/absensi_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/data/repositories_impl/absensi_repository_impl.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/domain/models/absensi_model.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/domain/repositories/absensi_repository.dart';
import 'package:my_halaqoh/src/modules/guru_dashboard/presentation/cubits/dashboard_summary_cubit.dart';
import 'package:my_halaqoh/src/modules/guru_dashboard/presentation/cubits/dashboard_summary_state.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/datasources/local/hafalan_santri_local_data_source.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/datasources/remote/source/abstract/hafalan_santri_remote_datasource.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/data/repositories_impl/hafalan_santri_repository_impl.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/models/hafalan_santri_model.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/repositories/hafalan_santri_repository.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/target_hafalan_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/guru_repository.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/halaqoh_repository.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/santri_repository.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/target_hafalan_repository.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/guru_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/guru_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/target_hafalan_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/target_hafalan_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockGuruRepository extends Mock implements GuruRepository {}

class MockSantriRepository extends Mock implements SantriRepository {}

class MockHalaqohRepository extends Mock implements HalaqohRepository {}

class MockTargetHafalanRepository extends Mock
    implements TargetHafalanRepository {}

class MockAbsensiRepository extends Mock implements AbsensiRepository {}

class MockHafalanRepository extends Mock implements HafalanSantriRepository {}

class MockHafalanLocal extends Mock implements HafalanSantriLocalDataSource {}

class MockHafalanRemote extends Mock implements HafalanSantriRemoteDataSource {}

class MockAbsensiLocal extends Mock implements AbsensiLocalDataSource {}

class MockAbsensiRemote extends Mock implements AbsensiRemoteDataSource {}

class MockActivityLog extends Mock implements ActivityLogService {}

class MockSyncWatermarkService extends Mock implements SyncWatermarkService {}

class MockWaliSantriNotificationService extends Mock
    implements WaliSantriNotificationService {}

HafalanSantriModel _makeHafalan(String id, {String halaqohId = 'h1', String santriId = 's1'}) {
  final now = DateTime(2026, 12, 11, 9, 0);
  return HafalanSantriModel(
    id: id,
    santriId: santriId,
    guruId: 'g1',
    halaqohId: halaqohId,
    tanggalSetoran: now,
    jenis: 'Ziyadah',
    surahId: 78,
    surahName: 'An-Naba',
    ayatMulai: 1,
    ayatSelesai: 40,
    juz: 30,
    nilaiKelancaran: 90,
    nilaiTajwid: 90,
    createdAt: now,
    isSynced: true,
  );
}

AbsensiModel _makeAbsensi(String id, {String halaqohId = 'h1', DateTime? tanggal}) {
  final dt = tanggal ?? DateTime(2026, 12, 11, 5, 0);
  return AbsensiModel(
    id: id,
    halaqohId: halaqohId,
    guruId: 'g1',
    tanggal: dt,
    sesi: 'shubuh',
    records: const [],
    createdAt: dt,
    updatedAt: dt,
    isSynced: true,
  );
}

void main() {
  group('Tahap 1 — Master Data Cubits idempotent watchAll() & stop()', () {
    test('GuruCubit.watchAll() is idempotent and stop() resets subscription', () async {
      final repo = MockGuruRepository();
      final controller1 = StreamController<List<GuruModel>>();
      final controller2 = StreamController<List<GuruModel>>();
      var callCount = 0;

      when(() => repo.watchAll()).thenAnswer((_) {
        callCount++;
        return callCount == 1 ? controller1.stream : controller2.stream;
      });

      final cubit = GuruCubit(repo);
      cubit.watchAll();
      cubit.watchAll(); // duplicate -> ignored
      cubit.watchAll(); // duplicate -> ignored

      expect(callCount, 1);

      controller1.add(const []);
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state, const GuruState.loaded([]));

      // Calling watchAll() again while loaded is still a no-op
      cubit.watchAll();
      expect(callCount, 1);

      // stop() cancels and resets to initial so next login can subscribe again
      cubit.stop();
      expect(cubit.state, const GuruState.initial());
      expect(controller1.hasListener, isFalse);

      cubit.watchAll();
      expect(callCount, 2);

      await cubit.close();
      await controller1.close();
      await controller2.close();
    });

    test('SantriCubit.watchAll(force: true) re-subscribes explicitly', () async {
      final repo = MockSantriRepository();
      var callCount = 0;
      when(() => repo.watchAll()).thenAnswer((_) {
        callCount++;
        return Stream<List<SantriModel>>.value(const []);
      });

      final cubit = SantriCubit(repo);
      cubit.watchAll();
      cubit.watchAll();
      expect(callCount, 1);

      cubit.watchAll(force: true);
      expect(callCount, 2);

      cubit.stop();
      expect(cubit.state, const SantriState.initial());
      await cubit.close();
    });

    test('HalaqohCubit & TargetHafalanCubit support idempotent watchAll and stop', () async {
      final halaqohRepo = MockHalaqohRepository();
      final targetRepo = MockTargetHafalanRepository();
      var hCalls = 0;
      var tCalls = 0;

      when(() => halaqohRepo.watchAll()).thenAnswer((_) {
        hCalls++;
        return Stream<List<HalaqohModel>>.value(const []);
      });
      when(() => targetRepo.watchAll()).thenAnswer((_) {
        tCalls++;
        return Stream<List<TargetHafalanModel>>.value(const []);
      });

      final hCubit = HalaqohCubit(halaqohRepo);
      final tCubit = TargetHafalanCubit(targetRepo);

      hCubit.watchAll();
      hCubit.watchAll();
      tCubit.watchAll();
      tCubit.watchAll();

      expect(hCalls, 1);
      expect(tCalls, 1);

      hCubit.stop();
      tCubit.stop();
      expect(hCubit.state, const HalaqohState.initial());
      expect(tCubit.state, const TargetHafalanState.initial());

      await hCubit.close();
      await tCubit.close();
    });

    test('GuruCubit.watchAll() recovers automatically after error state', () async {
      final repo = MockGuruRepository();
      var calls = 0;
      when(() => repo.watchAll()).thenAnswer((_) {
        calls++;
        if (calls == 1) {
          return Stream<List<GuruModel>>.error('permission-denied');
        }
        return Stream<List<GuruModel>>.value(const []);
      });

      final cubit = GuruCubit(repo);
      cubit.watchAll();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state, isA<GuruState>());
      final isErr = cubit.state.maybeWhen(error: (_) => true, orElse: () => false);
      expect(isErr, isTrue);

      // Should NOT be blocked by idempotency guard because previous state errored
      cubit.watchAll();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);
      expect(cubit.state, const GuruState.loaded([]));

      await cubit.close();
    });
  });

  group('Tahap 2 — DashboardSummaryCubit prevents double remote subscribe', () {
    test('re-calling loadDashboardData for same halaqohId keeps existing Firestore streams', () async {
      final absensiRepo = MockAbsensiRepository();
      final hafalanRepo = MockHafalanRepository();

      when(() => absensiRepo.watchByHalaqoh(any()))
          .thenAnswer((_) => const Stream<List<AbsensiModel>>.empty());
      when(() => absensiRepo.watchByHalaqohFromRemote(any()))
          .thenAnswer((_) => const Stream<List<AbsensiModel>>.empty());
      when(() => hafalanRepo.watchAnyChanges())
          .thenAnswer((_) => const Stream<void>.empty());
      when(() => hafalanRepo.watchByHalaqohFromRemote(any()))
          .thenAnswer((_) => const Stream<List<HafalanSantriModel>>.empty());
      when(() => hafalanRepo.getHafalanByHalaqohAndDate(any(), any()))
          .thenReturn(const []);
      when(() => hafalanRepo.getRecentHafalanBySantriIds(any(), limit: any(named: 'limit')))
          .thenReturn(const []);

      final cubit = DashboardSummaryCubit(absensiRepo, hafalanRepo);

      // Call 1: Halaqoh loaded before Santri (2 santri IDs)
      cubit.loadDashboardData(
        halaqohId: 'h1',
        santriIds: const ['s1', 's2'],
        santriNameMap: const {},
      );
      // Call 2: SantriCubit resolves with names & 3 santri IDs for SAME halaqohId
      cubit.loadDashboardData(
        halaqohId: 'h1',
        santriIds: const ['s1', 's2', 's3'],
        santriNameMap: const {'s1': 'Ahmad', 's2': 'Budi', 's3': 'Candra'},
      );

      verify(() => absensiRepo.watchByHalaqohFromRemote('h1')).called(1);
      verify(() => hafalanRepo.watchByHalaqohFromRemote('h1')).called(1);

      // Total santri count was still recomputed locally to 3
      final totalCount = cubit.state.maybeWhen(
        loaded: (_, total, _, _, _, _, _) => total,
        orElse: () => -1,
      );
      expect(totalCount, 3);

      // Call 3: Switching to a DIFFERENT halaqohId (e.g. Guru Badal) DOES re-subscribe
      cubit.loadDashboardData(
        halaqohId: 'h2',
        santriIds: const ['s9'],
        santriNameMap: const {'s9': 'Zaid'},
      );
      verify(() => absensiRepo.watchByHalaqohFromRemote('h2')).called(1);
      verify(() => hafalanRepo.watchByHalaqohFromRemote('h2')).called(1);

      await cubit.close();
    });
  });

  group('Tahap 3 — HafalanSantriRepositoryImpl watermark sync & empty guard', () {
    final fixedNow = DateTime(2026, 12, 11, 10, 0);
    final expectedSince = fixedNow.subtract(const Duration(days: 7));

    test('first cold start runs 1x full seed then attaches 7-day bounded delta listener', () async {
      final local = MockHafalanLocal();
      final remote = MockHafalanRemote();
      final log = MockActivityLog();
      final watermark = MockSyncWatermarkService();

      final seededRecords = [_makeHafalan('r1'), _makeHafalan('r2')];

      when(() => watermark.getHafalanSeedState('h1')).thenAnswer((_) async => null);
      when(() => remote.fetchByHalaqoh('h1')).thenAnswer((_) async => seededRecords);
      when(() => local.putAllIfChanged(any())).thenAnswer((_) async => true);
      when(() => watermark.markHafalanSeeded('h1', hadRecords: true))
          .thenAnswer((_) async {});
      when(() => remote.watchByHalaqohChanges('h1', since: expectedSince))
          .thenAnswer((_) => const Stream<HafalanRemoteDelta>.empty());

      final repo = HafalanSantriRepositoryImpl(
        local,
        remote,
        log,
        watermarkService: watermark,
        clock: () => fixedNow,
      );

      final emissions = await repo.watchByHalaqohFromRemote('h1').toList();

      expect(emissions.length, 1);
      expect(emissions.first.length, 2);
      verify(() => remote.fetchByHalaqoh('h1')).called(1);
      verify(() => watermark.markHafalanSeeded('h1', hadRecords: true)).called(1);
      verify(() => remote.watchByHalaqohChanges('h1', since: expectedSince)).called(1);
    });

    test('subsequent cold start skips full seed when watermark & local Hive exist', () async {
      final local = MockHafalanLocal();
      final remote = MockHafalanRemote();
      final log = MockActivityLog();
      final watermark = MockSyncWatermarkService();

      when(() => watermark.getHafalanSeedState('h1')).thenAnswer((_) async => true);
      when(() => local.hasAnyRecordsForHalaqoh('h1')).thenAnswer((_) async => true);
      when(() => remote.watchByHalaqohChanges('h1', since: expectedSince))
          .thenAnswer((_) => const Stream<HafalanRemoteDelta>.empty());

      final repo = HafalanSantriRepositoryImpl(
        local,
        remote,
        log,
        watermarkService: watermark,
        clock: () => fixedNow,
      );

      await repo.watchByHalaqohFromRemote('h1').toList();

      verifyNever(() => remote.fetchByHalaqoh(any()));
      verify(() => remote.watchByHalaqohChanges('h1', since: expectedSince)).called(1);
    });

    test('auto-heals and re-seeds if watermark is true but Hive was unexpectedly wiped', () async {
      final local = MockHafalanLocal();
      final remote = MockHafalanRemote();
      final log = MockActivityLog();
      final watermark = MockSyncWatermarkService();

      when(() => watermark.getHafalanSeedState('h1')).thenAnswer((_) async => true);
      when(() => local.hasAnyRecordsForHalaqoh('h1')).thenAnswer((_) async => false);
      when(() => remote.fetchByHalaqoh('h1'))
          .thenAnswer((_) async => [_makeHafalan('r1')]);
      when(() => local.putAllIfChanged(any())).thenAnswer((_) async => true);
      when(() => watermark.markHafalanSeeded('h1', hadRecords: true))
          .thenAnswer((_) async {});
      when(() => remote.watchByHalaqohChanges('h1', since: expectedSince))
          .thenAnswer((_) => const Stream<HafalanRemoteDelta>.empty());

      final repo = HafalanSantriRepositoryImpl(
        local,
        remote,
        log,
        watermarkService: watermark,
        clock: () => fixedNow,
      );

      await repo.watchByHalaqohFromRemote('h1').toList();

      verify(() => remote.fetchByHalaqoh('h1')).called(1);
    });

    test('seedFromRemoteIfEmpty caches empty santriId in session and resets on clearSessionCache()', () async {
      final local = MockHafalanLocal();
      final remote = MockHafalanRemote();
      final log = MockActivityLog();

      when(() => local.getAllZiyadahBySantriId('s_empty')).thenReturn(const []);
      when(() => local.getHafalanBySantriId('s_empty', any(), any()))
          .thenReturn(const []);
      when(() => remote.fetchBySantriId('s_empty')).thenAnswer((_) async => const []);

      final repo = HafalanSantriRepositoryImpl(
        local,
        remote,
        log,
        clock: () => fixedNow,
      );

      await repo.seedFromRemoteIfEmpty('s_empty');
      await repo.seedFromRemoteIfEmpty('s_empty');
      await repo.seedFromRemoteIfEmpty('s_empty');

      verify(() => remote.fetchBySantriId('s_empty')).called(1);

      repo.clearSessionCache();
      await repo.seedFromRemoteIfEmpty('s_empty');
      verify(() => remote.fetchBySantriId('s_empty')).called(1);
    });
  });

  group('Tahap 3 — AbsensiRepositoryImpl watermark sync & deduplicated seed', () {
    final fixedNow = DateTime(2026, 12, 11, 10, 0);
    final expectedSince = fixedNow.subtract(const Duration(days: 7));

    test('subsequent cold start skips getByHalaqoh and emits full local history + bounded updates', () async {
      final local = MockAbsensiLocal();
      final remote = MockAbsensiRemote();
      final log = MockActivityLog();
      final watermark = MockSyncWatermarkService();

      final octRecord = _makeAbsensi('a_oct', tanggal: DateTime(2026, 10, 22));
      final todayRecord = _makeAbsensi('a_today', tanggal: DateTime(2026, 12, 11));
      final localStore = <AbsensiModel>[octRecord];

      when(() => watermark.getAbsensiSeedState('h1')).thenAnswer((_) async => true);
      when(() => local.getByHalaqoh('h1')).thenAnswer((_) async => List.of(localStore));
      when(() => local.putAll(any())).thenAnswer((inv) async {
        final incoming = inv.positionalArguments.first as List<AbsensiModel>;
        for (final item in incoming) {
          localStore.removeWhere((e) => e.id == item.id);
          localStore.add(item);
        }
      });
      when(() => remote.watchByHalaqoh('h1', updatedSince: expectedSince))
          .thenAnswer((_) => Stream<List<AbsensiModel>>.value([todayRecord]));

      final repo = AbsensiRepositoryImpl(
        remote,
        local,
        log,
        watermarkService: watermark,
        clock: () => fixedNow,
      );

      final emissions = await repo.watchByHalaqohFromRemote('h1').toList();

      verifyNever(() => remote.getByHalaqoh(any()));
      verify(() => remote.watchByHalaqoh('h1', updatedSince: expectedSince)).called(1);

      // Emission 1: cached Oct record; Emission 2: Oct + Today merged from Hive!
      expect(emissions.length, 2);
      expect(emissions.first.map((e) => e.id), ['a_oct']);
      expect(emissions.last.map((e) => e.id), containsAll(['a_oct', 'a_today']));
    });

    test('concurrent seedFromRemoteIfEmpty + watchByHalaqohFromRemote share 1 Firestore getByHalaqoh call', () async {
      final local = MockAbsensiLocal();
      final remote = MockAbsensiRemote();
      final log = MockActivityLog();
      final watermark = MockSyncWatermarkService();

      final completer = Completer<List<AbsensiModel>>();
      when(() => watermark.getAbsensiSeedState('h1')).thenAnswer((_) async => null);
      when(() => local.getByHalaqoh('h1')).thenAnswer((_) async => const []);
      when(() => local.putAll(any())).thenAnswer((_) async {});
      when(() => watermark.markAbsensiSeeded('h1', hadRecords: true))
          .thenAnswer((_) async {});
      when(() => remote.getByHalaqoh('h1')).thenAnswer((_) => completer.future);
      when(() => remote.watchByHalaqoh('h1', updatedSince: expectedSince))
          .thenAnswer((_) => const Stream<List<AbsensiModel>>.empty());

      final repo = AbsensiRepositoryImpl(
        remote,
        local,
        log,
        watermarkService: watermark,
        clock: () => fixedNow,
      );

      final seedFuture = repo.seedFromRemoteIfEmpty('h1');
      final streamFuture = repo.watchByHalaqohFromRemote('h1').toList();

      await Future<void>.delayed(Duration.zero);
      completer.complete([_makeAbsensi('a1')]);

      await Future.wait([seedFuture, streamFuture]);

      verify(() => remote.getByHalaqoh('h1')).called(1);
    });
  });

  group('Tahap 3 — SyncWatermarkService persistence & logout clearAll()', () {
    test('persists seed states and clearAll() only removes watermark keys', () async {
      SharedPreferences.setMockInitialValues({'unrelated_theme_key': 'dark'});
      final service = SyncWatermarkService();

      expect(await service.getHafalanSeedState('h1'), isNull);
      expect(await service.getAbsensiSeedState('h1'), isNull);

      await service.markHafalanSeeded('h1', hadRecords: true);
      await service.markAbsensiSeeded('h1', hadRecords: false);

      expect(await service.getHafalanSeedState('h1'), isTrue);
      expect(await service.getAbsensiSeedState('h1'), isFalse);

      await service.clearAll();

      expect(await service.getHafalanSeedState('h1'), isNull);
      expect(await service.getAbsensiSeedState('h1'), isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('unrelated_theme_key'), 'dark');
    });
  });

  group('Tahap 4 — Role-Scoped Master Data Cubits', () {
    test('GuruCubit.watchById scopes to 1 doc and is idempotent per guruId', () async {
      final repo = MockGuruRepository();
      when(() => repo.watchById(any()))
          .thenAnswer((_) => Stream<List<GuruModel>>.value(const []));

      final cubit = GuruCubit(repo);
      cubit.watchById('g1');
      cubit.watchById('g1'); // duplicate -> ignored
      verify(() => repo.watchById('g1')).called(1);
      verifyNever(() => repo.watchAll());

      cubit.watchById('g2'); // different scope -> subscribes
      verify(() => repo.watchById('g2')).called(1);

      await cubit.close();
    });

    test('HalaqohCubit scopes by guruId or santriId without calling watchAll', () async {
      final repo = MockHalaqohRepository();
      when(() => repo.watchByGuruId(any()))
          .thenAnswer((_) => Stream<List<HalaqohModel>>.value(const []));
      when(() => repo.watchBySantriId(any()))
          .thenAnswer((_) => Stream<List<HalaqohModel>>.value(const []));

      final cubit = HalaqohCubit(repo);
      cubit.watchByGuruId('g1');
      cubit.watchByGuruId('g1');
      verify(() => repo.watchByGuruId('g1')).called(1);
      verifyNever(() => repo.watchAll());

      cubit.watchBySantriId('s1');
      cubit.watchBySantriId('s1');
      verify(() => repo.watchBySantriId('s1')).called(1);

      await cubit.close();
    });

    test('SantriCubit scopes by ID, halaqoh members (order-invariant), fallback halaqohId, and setEmpty', () async {
      final repo = MockSantriRepository();
      when(() => repo.watchById(any()))
          .thenAnswer((_) => Stream<List<SantriModel>>.value(const []));
      when(() => repo.watchByIds(any()))
          .thenAnswer((_) => Stream<List<SantriModel>>.value(const []));
      when(() => repo.watchByHalaqohId(any()))
          .thenAnswer((_) => Stream<List<SantriModel>>.value(const []));

      final cubit = SantriCubit(repo);

      // Wali Santri: 1 doc
      cubit.watchById('s1');
      cubit.watchById('s1');
      verify(() => repo.watchById('s1')).called(1);
      verifyNever(() => repo.watchAll());

      // Guru: halaqoh members — order-invariant scope key avoids re-subscribing
      cubit.watchByHalaqohMembers(santriIds: const ['s3', 's1', 's2'], halaqohId: 'h1');
      cubit.watchByHalaqohMembers(santriIds: const ['s1', 's2', 's3'], halaqohId: 'h1');
      verify(() => repo.watchByIds(['s1', 's2', 's3'])).called(1);

      // Fallback when halaqoh.santriIds is empty
      cubit.watchByHalaqohMembers(santriIds: const [], halaqohId: 'h2');
      verify(() => repo.watchByHalaqohId('h2')).called(1);

      // Guru without halaqoh: 0 Firestore reads, emits loaded([])
      cubit.setEmpty();
      expect(cubit.state, const SantriState.loaded([]));

      await cubit.close();
    });

    test('TargetHafalanCubit.loadAll() is one-shot idempotent and resets on stop()', () async {
      final repo = MockTargetHafalanRepository();
      when(() => repo.getAll())
          .thenAnswer((_) async => const Right(<TargetHafalanModel>[]));

      final cubit = TargetHafalanCubit(repo);
      await cubit.loadAll();
      await cubit.loadAll(); // already loaded -> no-op
      verify(() => repo.getAll()).called(1);
      verifyNever(() => repo.watchAll());

      cubit.stop();
      await cubit.loadAll(); // after logout/stop -> fetches again
      verify(() => repo.getAll()).called(1);

      await cubit.close();
    });
  });

  group('Tahap 5 — NotificationBadgeCubit scopes Wali Santri listener by halaqohId', () {
    test('forwards halaqohId and upgrades subscription when halaqohId becomes known', () async {
      final service = MockWaliSantriNotificationService();
      when(
        () => service.watchNotificationsForSantri(
          any(),
          any(),
          halaqohId: any(named: 'halaqohId'),
        ),
      ).thenAnswer((_) => const Stream<List<WaliSantriNotificationItem>>.empty());

      final cubit = NotificationBadgeCubit(service);

      // Start with scoped halaqohId -> idempotent on repeat calls
      await cubit.start(
        isWaliSantri: true,
        linkedDocId: 's1',
        uid: 'u1',
        halaqohId: 'h1',
      );
      await cubit.start(
        isWaliSantri: true,
        linkedDocId: 's1',
        uid: 'u1',
        halaqohId: 'h1',
      );
      verify(
        () => service.watchNotificationsForSantri('s1', 'u1', halaqohId: 'h1'),
      ).called(1);

      // Switching halaqohId re-subscribes with new scope
      await cubit.start(
        isWaliSantri: true,
        linkedDocId: 's1',
        uid: 'u1',
        halaqohId: 'h2',
      );
      verify(
        () => service.watchNotificationsForSantri('s1', 'u1', halaqohId: 'h2'),
      ).called(1);

      await cubit.close();
    });
  });
}
