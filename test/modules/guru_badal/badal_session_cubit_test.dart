import 'package:flutter_test/flutter_test.dart';
import 'package:my_halaqoh/src/modules/guru_badal/presentation/cubits/badal_session_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';

void main() {
  group('BadalSessionCubit', () {
    late BadalSessionCubit cubit;

    final dummyGuru = GuruModel(
      id: 'guru-123',
      nip: '198501012020011001',
      nama: 'Ustadz Ahmad',
      program: 'R',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    final dummyHalaqoh = HalaqohModel(
      id: 'halaqoh-123',
      nama: 'Halaqoh Abu Bakar',
      kelas: '7',
      guruId: 'guru-123',
      guruNama: 'Ustadz Ahmad',
      program: 'R',
      santriIds: ['s1', 's2'],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    setUp(() {
      cubit = BadalSessionCubit();
    });

    tearDown(() {
      cubit.close();
    });

    test('initial state should be idle', () {
      expect(cubit.state, const BadalSessionState.idle());
    });

    test('selectTargetGuru emits active state with target guru and halaqoh', () {
      cubit.selectTargetGuru(dummyGuru, dummyHalaqoh);

      expect(
        cubit.state,
        BadalSessionState.active(
          targetGuru: dummyGuru,
          targetHalaqoh: dummyHalaqoh,
        ),
      );

      cubit.state.maybeWhen(
        active: (guru, halaqoh) {
          expect(guru.id, 'guru-123');
          expect(guru.nama, 'Ustadz Ahmad');
          expect(halaqoh?.id, 'halaqoh-123');
          expect(halaqoh?.nama, 'Halaqoh Abu Bakar');
        },
        orElse: () => fail('State should be active'),
      );
    });

    test('clearSession resets state back to idle', () {
      cubit.selectTargetGuru(dummyGuru, dummyHalaqoh);
      expect(cubit.state, isA<BadalSessionState>());

      cubit.clearSession();
      expect(cubit.state, const BadalSessionState.idle());
    });
  });
}
