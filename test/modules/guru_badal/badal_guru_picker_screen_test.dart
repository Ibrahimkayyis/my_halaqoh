import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/core/theme/app_theme.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_cubit.dart';
import 'package:my_halaqoh/src/modules/guru_badal/presentation/cubits/badal_session_cubit.dart';
import 'package:my_halaqoh/src/modules/guru_badal/presentation/screens/badal_guru_picker_screen.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/guru_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/guru_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_state.dart';

class MockGuruCubit extends Mock implements GuruCubit {
  @override
  Future<void> close() async {}
}

class MockHalaqohCubit extends Mock implements HalaqohCubit {
  @override
  Future<void> close() async {}
}

class MockAuthCubit extends Mock implements AuthCubit {
  @override
  Future<void> close() async {}
}

void main() {
  late MockGuruCubit mockGuruCubit;
  late MockHalaqohCubit mockHalaqohCubit;
  late MockAuthCubit mockAuthCubit;
  late BadalSessionCubit badalSessionCubit;

  final now = DateTime(2026, 11, 27);

  final guruLong = GuruModel(
    id: 'g1',
    nip: '554202601018',
    nama: 'UST. DR. H. MUHAMMAD WANGSIT SATRIO PRAMUDANI, LC., M.PD.I.',
    program: 'R',
    isBadal: false,
    createdAt: now,
    updatedAt: now,
  );

  final guruTakhassus = GuruModel(
    id: 'g2',
    nip: '554202601023',
    nama: 'UST. MUHAMMAD HARISH AL ANSHORI',
    program: 'T',
    isBadal: false,
    createdAt: now,
    updatedAt: now,
  );

  final guruBadal = GuruModel(
    id: 'g3',
    nip: '554202601020B',
    nama: 'UST. MUHAMMAD ARJUNA - Badal',
    program: 'R',
    isBadal: true,
    createdAt: now,
    updatedAt: now,
  );

  final guruNoHalaqoh = GuruModel(
    id: 'g4',
    nip: '554202601043',
    nama: 'UST. BURHANUDDIN RABBANI',
    program: 'R',
    isBadal: false,
    createdAt: now,
    updatedAt: now,
  );

  final halaqohLong = HalaqohModel(
    id: 'h1',
    nama: 'HALAQOH UST. DR. H. MUHAMMAD WANGSIT SATRIO PRAMUDANI AL-HAFIDZ',
    kelas: '7, 8',
    program: 'R',
    guruId: 'g1',
    guruNama: guruLong.nama,
    santriIds: ['s1', 's2', 's3', 's4', 's5'],
    jumlahSantri: 5,
    createdAt: now,
    updatedAt: now,
  );

  final halaqohTakhassus = HalaqohModel(
    id: 'h2',
    nama: 'HALAQOH TAHFIDZ TAKHASSUS UST. MUHAMMAD HARISH AL ANSHORI',
    kelas: '10',
    program: 'T',
    guruId: 'g2',
    guruNama: guruTakhassus.nama,
    santriIds: ['s6', 's7'],
    jumlahSantri: 2,
    createdAt: now,
    updatedAt: now,
  );

  setUp(() {
    mockGuruCubit = MockGuruCubit();
    mockHalaqohCubit = MockHalaqohCubit();
    mockAuthCubit = MockAuthCubit();
    badalSessionCubit = BadalSessionCubit();

    when(() => mockGuruCubit.state).thenReturn(
      GuruState.loaded([guruLong, guruTakhassus, guruBadal, guruNoHalaqoh]),
    );
    when(() => mockGuruCubit.stream).thenAnswer((_) => const Stream.empty());

    when(() => mockHalaqohCubit.state).thenReturn(
      HalaqohState.loaded([halaqohLong, halaqohTakhassus]),
    );
    when(() => mockHalaqohCubit.stream).thenAnswer((_) => const Stream.empty());
  });

  tearDown(() async {
    await badalSessionCubit.close();
  });

  Future<void> pumpPicker(
    WidgetTester tester, {
    Size screenSize = const Size(390, 844),
    TextScaler textScaler = TextScaler.noScaling,
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = screenSize;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: screenSize, textScaler: textScaler),
        child: ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: themeMode,
            home: MultiBlocProvider(
              providers: [
                BlocProvider<GuruCubit>.value(value: mockGuruCubit),
                BlocProvider<HalaqohCubit>.value(value: mockHalaqohCubit),
                BlocProvider<AuthCubit>.value(value: mockAuthCubit),
                BlocProvider<BadalSessionCubit>.value(value: badalSessionCubit),
              ],
              child: const BadalGuruPickerScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('BadalGuruPickerScreen', () {
    testWidgets('renders active halaqoh teachers without ellipsis or overflow', (tester) async {
      await pumpPicker(tester);

      expect(tester.takeException(), isNull);

      // Badal and teachers without halaqoh must not be shown
      expect(find.textContaining('ARJUNA'), findsNothing);
      expect(find.textContaining('BURHANUDDIN'), findsNothing);

      // Full guru & halaqoh names must render without ellipsis truncation
      final guruTextFinder = find.text(guruLong.nama.toUpperCase());
      final halaqohTextFinder = find.text(halaqohLong.nama);
      expect(guruTextFinder, findsOneWidget);
      expect(halaqohTextFinder, findsOneWidget);

      final guruText = tester.widget<Text>(guruTextFinder);
      final halaqohText = tester.widget<Text>(halaqohTextFinder);
      expect(guruText.overflow, isNot(TextOverflow.ellipsis));
      expect(guruText.maxLines, isNull);
      expect(halaqohText.overflow, isNot(TextOverflow.ellipsis));
      expect(halaqohText.maxLines, isNull);
    });

    testWidgets('handles narrow screen and large text scaling without overflow', (tester) async {
      await pumpPicker(
        tester,
        screenSize: const Size(320, 480),
        textScaler: const TextScaler.linear(1.4),
      );

      expect(tester.takeException(), isNull);
      expect(find.text(guruLong.nama.toUpperCase()), findsOneWidget);
      expect(find.text(halaqohLong.nama), findsOneWidget);
    });

    testWidgets('renders cleanly in dark theme without overflow', (tester) async {
      await pumpPicker(tester, themeMode: ThemeMode.dark);

      expect(tester.takeException(), isNull);
      expect(find.text('Pilih Guru Halaqoh'), findsOneWidget);
    });

    testWidgets('filters by program chip and search query with reset option', (tester) async {
      await pumpPicker(tester);

      // Initially 2 active halaqoh teachers
      expect(find.text('Menampilkan 2 guru halaqoh'), findsOneWidget);

      // Tap Takhassus filter
      await tester.tap(find.text('Takhassus').first);
      await tester.pumpAndSettle();

      expect(find.text('Menampilkan 1 guru halaqoh'), findsOneWidget);
      expect(find.text(guruTakhassus.nama.toUpperCase()), findsOneWidget);
      expect(find.text(guruLong.nama.toUpperCase()), findsNothing);

      // Search non-existent text -> empty state + Reset Filter
      await tester.enterText(find.byType(TextField), 'TIDAK_ADA_XYZ');
      await tester.pumpAndSettle();

      expect(find.text('Tidak ada guru atau halaqoh yang sesuai'), findsOneWidget);
      await tester.ensureVisible(find.text('Reset Filter'));
      await tester.tap(find.text('Reset Filter'));
      await tester.pumpAndSettle();

      expect(find.text('Menampilkan 2 guru halaqoh'), findsOneWidget);
    });
  });
}
