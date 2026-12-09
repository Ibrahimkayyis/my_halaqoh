import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_halaqoh/src/core/widget/widgets.dart';

void main() {
  testWidgets(
    'ExpandableFabMenu is visibly rendered from frame 1 and works with floating AppSnackBar',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(411, 923);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      var tappedItem = false;

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  SafeArea(
                    child: Builder(
                      builder: (innerContext) => Center(
                        child: ElevatedButton(
                          onPressed: () {
                            AppSnackBar.showSuccess(
                              innerContext,
                              message: 'Laporan berhasil diunduh',
                            );
                          },
                          child: const Text('Show SnackBar'),
                        ),
                      ),
                    ),
                  ),
                  ExpandableFabMenu(
                    items: [
                      ExpandableFabItem(
                        icon: Icons.info_outline,
                        label: 'Lihat Keterangan',
                        onTap: () => tappedItem = true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // FAB icon must be visibly rendered with opacity 1.0 (not hidden by Opacity 0)
      final fabIconFinder = find.byIcon(Icons.grid_view_rounded);
      expect(fabIconFinder, findsOneWidget);
      final opacityAncestors = tester.widgetList<Opacity>(
        find.ancestor(of: fabIconFinder, matching: find.byType(Opacity)),
      );
      for (final opacityWidget in opacityAncestors) {
        expect(opacityWidget.opacity, equals(1.0));
      }

      // Trigger floating SnackBar — must not throw "Floating SnackBar presented off screen"
      await tester.tap(find.text('Show SnackBar'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Laporan berhasil diunduh'), findsOneWidget);

      // Dismiss SnackBar so the FAB underneath can be tapped
      await tester.tap(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byIcon(Icons.close_rounded),
        ),
      );
      await tester.pumpAndSettle();

      // Expand FAB, tap item, and verify auto-close
      await tester.tap(fabIconFinder);
      await tester.pumpAndSettle();
      expect(find.text('Lihat Keterangan'), findsOneWidget);

      await tester.tap(find.text('Lihat Keterangan'));
      await tester.pumpAndSettle();
      expect(tappedItem, isTrue);
      expect(find.text('Lihat Keterangan'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
