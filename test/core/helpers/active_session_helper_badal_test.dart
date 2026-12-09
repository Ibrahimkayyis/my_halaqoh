import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/core/helpers/active_session_helper.dart';
import 'package:my_halaqoh/src/modules/auth/domain/models/user_model.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_cubit.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_state.dart';
import 'package:my_halaqoh/src/modules/guru_badal/presentation/cubits/badal_session_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';

class MockAuthCubit extends Mock implements AuthCubit {}

void main() {
  group('ActiveSessionHelper - Badal Support', () {
    late MockAuthCubit mockAuthCubit;
    late BadalSessionCubit badalSessionCubit;

    final normalGuruUser = const UserModel(
      uid: 'uid-guru-1',
      identifier: '19800101',
      role: 'guru',
      displayName: 'Ustadz Ahmad',
      linkedDocId: 'guru-doc-1',
      programType: 'R',
      isBadal: false,
    );

    final badalGuruUser = const UserModel(
      uid: 'uid-badal-1',
      identifier: '554202601011B',
      role: 'guru',
      displayName: 'Ustadz Badaludin - Badal',
      linkedDocId: 'badal-doc-1',
      isBadal: true,
      parentGuruId: 'guru-doc-1',
    );

    final targetGuru = GuruModel(
      id: 'target-guru-doc-99',
      nip: '19750505',
      nama: 'Ustadz Target Asli',
      program: 'T',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    final targetHalaqoh = HalaqohModel(
      id: 'target-halaqoh-99',
      nama: 'Halaqoh Takhassus Ali',
      kelas: '10',
      guruId: 'target-guru-doc-99',
      guruNama: 'Ustadz Target Asli',
      program: 'T',
      santriIds: ['s1'],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    setUp(() {
      mockAuthCubit = MockAuthCubit();
      badalSessionCubit = BadalSessionCubit();

      when(() => mockAuthCubit.stream).thenAnswer((_) => const Stream.empty());
    });

    tearDown(() {
      badalSessionCubit.close();
    });

    Widget buildTestWidget(WidgetBuilder childBuilder) {
      return MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>.value(value: mockAuthCubit),
          BlocProvider<BadalSessionCubit>.value(value: badalSessionCubit),
        ],
        child: MaterialApp(
          home: Builder(builder: childBuilder),
        ),
      );
    }

    testWidgets('Normal teacher returns their own linkedDocId and programType', (tester) async {
      when(() => mockAuthCubit.state)
          .thenReturn(AuthState.authenticated(normalGuruUser));

      late String? linkedDocId;
      late String? programType;
      late bool isBadal;

      await tester.pumpWidget(buildTestWidget((context) {
        linkedDocId = ActiveSessionHelper.getActiveLinkedDocId(context);
        programType = ActiveSessionHelper.getActiveProgramType(context);
        isBadal = ActiveSessionHelper.isBadalActive(context);
        return const SizedBox.shrink();
      }));

      expect(linkedDocId, 'guru-doc-1');
      expect(programType, 'R');
      expect(isBadal, false);
    });

    testWidgets('Badal teacher before selecting target returns null for linkedDocId', (tester) async {
      when(() => mockAuthCubit.state)
          .thenReturn(AuthState.authenticated(badalGuruUser));

      late String? linkedDocId;
      late bool isBadal;

      await tester.pumpWidget(buildTestWidget((context) {
        linkedDocId = ActiveSessionHelper.getActiveLinkedDocId(context);
        isBadal = ActiveSessionHelper.isBadalActive(context);
        return const SizedBox.shrink();
      }));

      expect(linkedDocId, isNull);
      expect(isBadal, false);
    });

    testWidgets('Badal teacher after selecting target returns target guru id and program', (tester) async {
      when(() => mockAuthCubit.state)
          .thenReturn(AuthState.authenticated(badalGuruUser));
      badalSessionCubit.selectTargetGuru(targetGuru, targetHalaqoh);

      late String? linkedDocId;
      late String? programType;
      late bool isBadal;
      late UserModel? actualUser;
      late GuruModel? activeTargetGuru;
      late HalaqohModel? activeTargetHalaqoh;

      await tester.pumpWidget(buildTestWidget((context) {
        linkedDocId = ActiveSessionHelper.getActiveLinkedDocId(context);
        programType = ActiveSessionHelper.getActiveProgramType(context);
        isBadal = ActiveSessionHelper.isBadalActive(context);
        actualUser = ActiveSessionHelper.getActualBadalUser(context);
        activeTargetGuru = ActiveSessionHelper.getTargetGuru(context);
        activeTargetHalaqoh = ActiveSessionHelper.getTargetHalaqoh(context);
        return const SizedBox.shrink();
      }));

      expect(linkedDocId, 'target-guru-doc-99');
      expect(programType, 'T');
      expect(isBadal, true);
      expect(actualUser?.uid, 'uid-badal-1');
      expect(actualUser?.displayName, 'Ustadz Badaludin - Badal');
      expect(activeTargetGuru?.nama, 'Ustadz Target Asli');
      expect(activeTargetHalaqoh?.nama, 'Halaqoh Takhassus Ali');
    });
  });
}
