import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/core/quran/juz_model.dart';
import 'package:my_halaqoh/src/core/quran/juz_segment_model.dart';
import 'package:my_halaqoh/src/core/quran/quran_data.dart';
import 'package:my_halaqoh/src/core/quran/quran_service.dart';
import 'package:my_halaqoh/src/core/quran/surah_model.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/models/hafalan_santri_model.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/repositories/hafalan_santri_repository.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/presentation/cubits/progress_hafalan_cubit.dart';

class MockHafalanSantriRepository extends Mock
    implements HafalanSantriRepository {}

void main() {
  late MockHafalanSantriRepository mockRepo;
  late StreamController<List<HafalanSantriModel>> ziyadahStreamController;

  setUp(() {
    mockRepo = MockHafalanSantriRepository();
    ziyadahStreamController = StreamController<List<HafalanSantriModel>>.broadcast();

    when(() => mockRepo.watchAllZiyadahBySantriId(any()))
        .thenAnswer((_) => ziyadahStreamController.stream);
    when(() => mockRepo.seedFromRemoteIfEmpty(any()))
        .thenAnswer((_) async {});
    when(() => mockRepo.forceRefreshFromRemote(any()))
        .thenAnswer((_) async {});

    // Inject minimal test QuranData
    QuranService.instance.injectForTest(
      QuranData(
        surahs: [
          SurahModel(
            id: 1,
            name: 'Al-Fatihah',
            nameAr: 'الفاتحة',
            ayatCount: 7,
            juzStart: 1,
            juzMappings: [
              const JuzSegmentModel(juz: 1, ayatStart: 1, ayatEnd: 7),
            ],
          ),
        ],
        juz: [
          JuzModel(
            number: 1,
            totalAyat: 7,
            surahs: [
              const JuzSegmentModel(surahId: 1, ayatStart: 1, ayatEnd: 7),
            ],
          ),
        ],
      ),
    );
  });

  tearDown(() {
    ziyadahStreamController.close();
  });

  group('ProgressHafalanCubit', () {
    test('watchProgress with default forceRefresh: false calls seedFromRemoteIfEmpty', () async {
      final cubit = ProgressHafalanCubit(mockRepo);
      addTearDown(cubit.close);

      cubit.watchProgress('santri_1');

      verify(() => mockRepo.seedFromRemoteIfEmpty('santri_1')).called(1);
      verifyNever(() => mockRepo.forceRefreshFromRemote('santri_1'));
    });

    test('watchProgress with forceRefresh: true calls forceRefreshFromRemote', () async {
      final cubit = ProgressHafalanCubit(mockRepo);
      addTearDown(cubit.close);

      cubit.watchProgress('santri_1', forceRefresh: true);

      verify(() => mockRepo.forceRefreshFromRemote('santri_1')).called(1);
      verifyNever(() => mockRepo.seedFromRemoteIfEmpty('santri_1'));
    });

    test('emits loaded state with calculated progress when ziyadah stream emits', () async {
      final cubit = ProgressHafalanCubit(mockRepo);
      addTearDown(cubit.close);

      final states = <ProgressHafalanState>[];
      cubit.stream.listen(states.add);

      cubit.watchProgress('santri_1');

      final now = DateTime.now();
      final record = HafalanSantriModel(
        id: 'rec_1',
        santriId: 'santri_1',
        guruId: 'guru_1',
        halaqohId: 'halaqoh_1',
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
      );

      ziyadahStreamController.add([record]);

      await Future.delayed(const Duration(milliseconds: 50));

      expect(states.any((s) => s.maybeWhen(
        loaded: (progress) => progress.totalMemorized == 7,
        orElse: () => false,
      )), isTrue);
    });

    test('refresh method delegates to forceRefreshFromRemote', () async {
      final cubit = ProgressHafalanCubit(mockRepo);
      addTearDown(cubit.close);

      await cubit.refresh('santri_1');
      verify(() => mockRepo.forceRefreshFromRemote('santri_1')).called(1);
    });
  });
}
