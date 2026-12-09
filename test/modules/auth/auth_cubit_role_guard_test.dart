import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_halaqoh/src/core/services/device_service.dart';
import 'package:my_halaqoh/src/modules/auth/domain/models/device_session_model.dart';
import 'package:my_halaqoh/src/modules/auth/domain/models/user_model.dart';
import 'package:my_halaqoh/src/modules/auth/domain/repositories/auth_repository.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_cubit.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockDeviceService extends Mock implements DeviceService {}

class MockFirebaseUser extends Mock implements User {}

class FakeDeviceSessionModel extends Fake implements DeviceSessionModel {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeDeviceSessionModel());
  });

  group('AuthCubit - Mobile Role Guard', () {
    late MockAuthRepository mockRepo;
    late MockDeviceService mockDeviceService;
    late MockFirebaseUser mockUser;
    late StreamController<User?> authStreamController;
    late AuthCubit cubit;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockAuthRepository();
      mockDeviceService = MockDeviceService();
      mockUser = MockFirebaseUser();
      authStreamController = StreamController<User?>.broadcast();

      when(() => mockRepo.authStateChanges)
          .thenAnswer((_) => authStreamController.stream);
      when(() => mockRepo.signOut())
          .thenAnswer((_) async => const Right(null));
      when(() => mockDeviceService.getDeviceId()).thenReturn('dev_test_1');
      when(() => mockDeviceService.getDeviceName())
          .thenAnswer((_) async => 'Test Device');
      when(() => mockDeviceService.getPlatform()).thenReturn('android');
      when(() => mockRepo.registerSession(
            uid: any(named: 'uid'),
            role: any(named: 'role'),
            session: any(named: 'session'),
          )).thenAnswer((_) async => const Right(null));
      when(() => mockRepo.watchDeviceSession(
            uid: any(named: 'uid'),
            deviceId: any(named: 'deviceId'),
          )).thenAnswer((_) => const Stream.empty());

      cubit = AuthCubit(mockRepo, mockDeviceService);
    });

    tearDown(() async {
      await cubit.close();
      await authStreamController.close();
    });

    test('rejects admin login with friendly web-admin message and signs out',
        () async {
      const adminMeta = UserModel(
        uid: 'uid-admin',
        identifier: 'admin',
        role: 'admin',
        displayName: 'Admin Pesantren',
        linkedDocId: '',
      );
      when(() => mockRepo.getCurrentUserMeta())
          .thenAnswer((_) async => const Right(adminMeta));

      final emitted = <AuthState>[];
      final sub = cubit.stream.listen(emitted.add);

      cubit.checkAuthStatus();
      authStreamController.add(mockUser);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      verify(() => mockRepo.signOut()).called(1);
      expect(
        emitted,
        containsAllInOrder([
          const AuthState.loading(),
          const AuthState.error(AuthCubit.webAdminOnlyErrorMessage),
          const AuthState.unauthenticated(),
        ]),
      );

      await sub.cancel();
    });

    test(
        'rejects super_admin login with friendly web-admin message and signs out',
        () async {
      const superAdminMeta = UserModel(
        uid: 'uid-super',
        identifier: 'superadmin',
        role: 'super_admin',
        displayName: 'Super Admin',
        linkedDocId: '',
      );
      when(() => mockRepo.getCurrentUserMeta())
          .thenAnswer((_) async => const Right(superAdminMeta));

      final emitted = <AuthState>[];
      final sub = cubit.stream.listen(emitted.add);

      cubit.checkAuthStatus();
      authStreamController.add(mockUser);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      verify(() => mockRepo.signOut()).called(1);
      expect(
        emitted,
        containsAllInOrder([
          const AuthState.loading(),
          const AuthState.error(AuthCubit.webAdminOnlyErrorMessage),
          const AuthState.unauthenticated(),
        ]),
      );

      await sub.cancel();
    });

    test('rejects unknown role and signs out', () async {
      const unknownMeta = UserModel(
        uid: 'uid-unknown',
        identifier: '999',
        role: 'unknown_role',
        displayName: 'Unknown',
        linkedDocId: '',
      );
      when(() => mockRepo.getCurrentUserMeta())
          .thenAnswer((_) async => const Right(unknownMeta));

      final emitted = <AuthState>[];
      final sub = cubit.stream.listen(emitted.add);

      cubit.checkAuthStatus();
      authStreamController.add(mockUser);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      verify(() => mockRepo.signOut()).called(1);
      expect(
        emitted,
        containsAllInOrder([
          const AuthState.loading(),
          const AuthState.error('Role akun tidak valid. Hubungi admin.'),
          const AuthState.unauthenticated(),
        ]),
      );

      await sub.cancel();
    });

    test('allows guru login and emits authenticated', () async {
      const guruMeta = UserModel(
        uid: 'uid-guru',
        identifier: '19800101',
        role: 'guru',
        displayName: 'Ustadz Ahmad',
        linkedDocId: 'guru-1',
        programType: 'R',
      );
      when(() => mockRepo.getCurrentUserMeta())
          .thenAnswer((_) async => const Right(guruMeta));

      final emitted = <AuthState>[];
      final sub = cubit.stream.listen(emitted.add);

      cubit.checkAuthStatus();
      authStreamController.add(mockUser);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      verifyNever(() => mockRepo.signOut());
      expect(
        emitted,
        containsAllInOrder([
          const AuthState.loading(),
          const AuthState.authenticated(guruMeta),
        ]),
      );

      await sub.cancel();
    });

    test('allows santri login and emits authenticated', () async {
      const santriMeta = UserModel(
        uid: 'uid-santri',
        identifier: '2026001',
        role: 'santri',
        displayName: 'Muhammad',
        linkedDocId: 'santri-1',
        programType: 'T',
      );
      when(() => mockRepo.getCurrentUserMeta())
          .thenAnswer((_) async => const Right(santriMeta));

      final emitted = <AuthState>[];
      final sub = cubit.stream.listen(emitted.add);

      cubit.checkAuthStatus();
      authStreamController.add(mockUser);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      verifyNever(() => mockRepo.signOut());
      expect(
        emitted,
        containsAllInOrder([
          const AuthState.loading(),
          const AuthState.authenticated(santriMeta),
        ]),
      );

      await sub.cancel();
    });
  });
}
