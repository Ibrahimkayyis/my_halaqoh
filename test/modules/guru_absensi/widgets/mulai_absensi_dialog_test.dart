import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/presentation/widgets/mulai_absensi_dialog.dart';

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('id', null);
    await LocaleSettings.setLocale(AppLocale.id);
  });

  Widget buildTestWidget({
    String programType = 'reguler',
    void Function(DateTime, String)? onScanBarcode,
    void Function(DateTime, String)? onAbsensiManual,
    void Function(DateTime, String)? onTandaiSemuaHadir,
  }) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (context, child) => MaterialApp(
        locale: const Locale('id'),
        home: Scaffold(
          body: Center(
            child: MulaiAbsensiDialog(
              programType: programType,
              onScanBarcode: onScanBarcode ?? (_, _) {},
              onAbsensiManual: onAbsensiManual,
              onTandaiSemuaHadir: onTandaiSemuaHadir,
            ),
          ),
        ),
      ),
    );
  }

  group('MulaiAbsensiDialog - Program Reguler', () {
    testWidgets('renders locked date and only 2 sessions for reguler',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestWidget(programType: 'reguler'));
      await tester.pumpAndSettle();

      final todayStr =
          DateFormat('EEEE, dd/MM/yyyy', 'id').format(DateTime.now());
      expect(find.text(todayStr), findsOneWidget);

      // Lock icon and locked indicator text
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.tanggalTerkunciReguler),
          findsOneWidget);
      expect(find.text('Takhassus'), findsNothing);

      // Only 2 sessions for reguler
      expect(find.text(t.absensi.mulaiAbsensi.shubuh), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.maghrib), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.dhuha), findsNothing);
      expect(find.text(t.absensi.mulaiAbsensi.siang), findsNothing);
      expect(find.text(t.absensi.mulaiAbsensi.soreAshar), findsNothing);

      // Tapping date does not open DatePickerDialog
      await tester.tap(find.text(todayStr));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
    });
  });

  group('MulaiAbsensiDialog - Program Takhassus', () {
    testWidgets('renders editable date, takhassus badge, and 5 sessions',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestWidget(programType: 'takhassus'));
      await tester.pumpAndSettle();

      final todayStr =
          DateFormat('EEEE, dd/MM/yyyy', 'id').format(DateTime.now());
      expect(find.text(todayStr), findsOneWidget);

      // Edit calendar icon, badge, and hint
      expect(find.byIcon(Icons.edit_calendar_rounded), findsOneWidget);
      expect(find.text('Takhassus'), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.pilihTanggalHint), findsOneWidget);

      // 5 sessions for takhassus
      expect(find.text(t.absensi.mulaiAbsensi.shubuh), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.dhuha), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.siang), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.soreAshar), findsOneWidget);
      expect(find.text(t.absensi.mulaiAbsensi.maghrib), findsOneWidget);

      // Tapping date opens DatePickerDialog
      await tester.tap(find.text(todayStr));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);

      // Cancel date picker
      await tester.tap(find.text(t.absensi.batal));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
    });

    testWidgets(
        'passes selected date and session to action callback on manual attendance',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      DateTime? capturedDate;
      String? capturedSesi;

      await tester.pumpWidget(
        buildTestWidget(
          programType: 'takhassus',
          onAbsensiManual: (date, sesi) {
            capturedDate = date;
            capturedSesi = sesi;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Select Dhuha session
      await tester.tap(find.text(t.absensi.mulaiAbsensi.dhuha));
      await tester.pumpAndSettle();

      // Ensure manual attendance button is visible and tap it
      final manualBtn = find.text(t.absensi.mulaiAbsensi.manualAttendance);
      await tester.ensureVisible(manualBtn);
      await tester.tap(manualBtn);
      await tester.pumpAndSettle();

      expect(capturedDate, isNotNull);
      expect(capturedSesi, 'dhuha');
    });
  });
}
