import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_halaqoh/src/core/service_locator/service_locator.dart';
import 'package:my_halaqoh/src/core/services/activity_log_service.dart';
import 'package:my_halaqoh/src/core/services/device_service.dart';
import 'package:my_halaqoh/src/core/services/sync_watermark_service.dart';
import 'package:my_halaqoh/src/modules/auth/domain/models/device_session_model.dart';
import 'package:my_halaqoh/src/modules/auth/domain/models/user_model.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/repositories/hafalan_santri_repository.dart';
import 'package:my_halaqoh/src/modules/master_data/data/datasources/local/master_data_local_datasource.dart';
import 'package:my_halaqoh/src/modules/notifications/presentation/cubits/notification_badge_cubit.dart';
import 'package:my_halaqoh/src/modules/auth/domain/repositories/auth_repository.dart';
import 'package:my_halaqoh/src/modules/notifications/domain/repositories/notification_repository.dart';
import 'package:my_halaqoh/src/modules/notifications/presentation/cubits/notification_cubit.dart';
import 'auth_state.dart';

class AuthCubit extends Cubit<AuthState> {
  final AuthRepository _repository;
  final DeviceService _deviceService;
  StreamSubscription? _authSubscription;
  StreamSubscription<DeviceSessionModel?>? _sessionSubscription;
  String? _currentSessionId;

  AuthCubit(this._repository, this._deviceService) : super(const AuthState.initial());

  /// Checks if the user is already logged in or not.
  /// Automatically listens to Firebase Auth changes.
  void checkAuthStatus() {
    emit(const AuthState.loading());

    _authSubscription?.cancel();
    _authSubscription = _repository.authStateChanges.listen((user) async {
      if (user == null) {
        emit(const AuthState.unauthenticated());
      } else {
        await _fetchUserMeta();
      }
    });
  }

  static const Set<String> _validMobileRoles = {
    'guru',
    'santri',
  };

  static const Set<String> _webOnlyRoles = {
    'admin',
    'super_admin',
  };

  static const String webAdminOnlyErrorMessage =
      'Akun Admin dan Super Admin hanya dapat diakses melalui Web Admin MyHalaqoh.';

  Future<void> _clearUserPrefs(String? uid) async {
    if (uid == null || uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('notification_enabled_$uid');
      await prefs.remove('read_notifications_$uid');
    } catch (_) {}
  }

  /// Clears persistent incremental-sync watermarks and in-memory repository
  /// session caches whenever Hive is wiped, ensuring the next login cleanly
  /// re-seeds full history from Firestore.
  Future<void> _clearLocalSyncState() async {
    try {
      if (sl.isRegistered<SyncWatermarkService>()) {
        await sl<SyncWatermarkService>().clearAll();
      }
      if (sl.isRegistered<HafalanSantriRepository>()) {
        sl<HafalanSantriRepository>().clearSessionCache();
      }
    } catch (_) {}
  }

  Future<void> _fetchUserMeta() async {
    final result = await _repository.getCurrentUserMeta();
    await result.fold((failure) async {
      // Sign out dari Firebase Auth terlebih dahulu
      await _repository.signOut();

      // Bersihkan semua Hive cache agar tidak ada data stale
      // yang tertinggal saat database di-reset atau state tidak valid
      try {
        await Hive.deleteFromDisk();
      } catch (_) {
        // Abaikan error jika Hive belum terinisialisasi
      }
      await _clearLocalSyncState();

      emit(AuthState.error(failure));
      emit(const AuthState.unauthenticated());
    }, (userMeta) async {
      if (!_validMobileRoles.contains(userMeta.role)) {
        await _repository.signOut();
        await _clearUserPrefs(userMeta.uid);
        try {
          await Hive.deleteFromDisk();
        } catch (_) {}
        await _clearLocalSyncState();
        final message = _webOnlyRoles.contains(userMeta.role)
            ? webAdminOnlyErrorMessage
            : 'Role akun tidak valid. Hubungi admin.';
        emit(AuthState.error(message));
        emit(const AuthState.unauthenticated());
        return;
      }
      // Ensure local Hive boxes are open (re-opens cleanly after Hive.deleteFromDisk()
      // on logout, rejected login, or session eviction in the same app run).
      try {
        if (sl.isRegistered<MasterDataLocalDataSource>()) {
          await sl<MasterDataLocalDataSource>().init();
        }
      } catch (_) {}
      await _establishDeviceSession(userMeta);
      emit(AuthState.authenticated(userMeta));
    });
  }

  Future<void> _establishDeviceSession(UserModel userMeta) async {
    final deviceId = _deviceService.getDeviceId();
    final deviceName = await _deviceService.getDeviceName();
    final platform = _deviceService.getPlatform();

    _currentSessionId = '${deviceId}_${DateTime.now().millisecondsSinceEpoch}';

    String? fcmToken;
    try {
      fcmToken = await sl<NotificationRepository>().getTokenOnly();
    } catch (_) {}

    final session = DeviceSessionModel(
      deviceId: deviceId,
      deviceName: deviceName,
      sessionId: _currentSessionId!,
      fcmToken: fcmToken,
      lastActiveAt: DateTime.now(),
      platform: platform,
    );

    try {
      await _repository.registerSession(
        uid: userMeta.uid,
        role: userMeta.role,
        session: session,
      );
    } catch (_) {}

    // Start listening for session termination or displacement
    _sessionSubscription?.cancel();
    _sessionSubscription = _repository
        .watchDeviceSession(uid: userMeta.uid, deviceId: deviceId)
        .listen(
      (remoteSession) async {
        if (remoteSession == null) return;

        if (remoteSession.isTerminated) {
          // Terminated by eviction with specific device name
          await _handleSessionTerminated(
              remoteSession.terminatedBy ?? 'Perangkat Lain');
        } else if (remoteSession.sessionId.isNotEmpty &&
            remoteSession.sessionId != _currentSessionId) {
          // Session ID displaced
          await _handleSessionTerminated(remoteSession.deviceName);
        }
      },
      onError: (_) {
        // Silently ignore stream errors so debug mode does not pause on transient network issues
      },
    );
  }

  Future<void> _handleSessionTerminated(String deviceName) async {
    _sessionSubscription?.cancel();
    _sessionSubscription = null;
    _currentSessionId = null;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      try {
        await sl<NotificationCubit>().clearToken(uid);
      } catch (_) {}
    }

    // Stop active Firestore notification listeners BEFORE signOut() revokes permissions.
    await sl<NotificationBadgeCubit>().stop();

    await _repository.signOut();
    sl<ActivityLogService>().clearCache();
    await _clearUserPrefs(uid);

    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    await _clearLocalSyncState();

    emit(AuthState.terminatedByOtherDevice(deviceName: deviceName));
  }

  Future<void> login(String identifier, String password) async {
    // Pause the authStateChanges subscription during the login attempt.
    // Without this, a failed signIn leaves Firebase Auth state unchanged
    // (still null/unauthenticated). The active stream would then immediately
    // re-emit unauthenticated, overwriting the error state before
    // BlocListener on LoginScreen has a chance to show the error SnackBar.
    _authSubscription?.pause();

    emit(const AuthState.loading());
    final result = await _repository.signIn(identifier, password);

    result.fold(
      (failure) {
        // Resume the subscription first so future auth changes are tracked,
        // then emit the error so BlocListener can display the SnackBar.
        _authSubscription?.resume();
        emit(AuthState.error(failure));
      },
      // On success: resume the subscription and let the authStateChanges
      // stream fire _fetchUserMeta — it will emit authenticated automatically.
      (_) => _authSubscription?.resume(),
    );
  }

  Future<void> logout() async {
    emit(const AuthState.loading());

    _sessionSubscription?.cancel();
    _sessionSubscription = null;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    final deviceId = _deviceService.getDeviceId();

    if (uid != null) {
      await _repository.unregisterSession(uid: uid, deviceId: deviceId);
      await sl<NotificationCubit>().clearToken(uid);
    }

    _currentSessionId = null;

    // Stop the global notification badge pipeline BEFORE signOut() revokes
    // Firestore permissions so active listeners don't emit permission-denied.
    await sl<NotificationBadgeCubit>().stop();

    await _repository.signOut();

    // Clear the ActivityLogService in-memory user meta cache so a different
    // account logging in on this device never reuses stale role/displayName
    // metadata (rule §13.5.4).
    sl<ActivityLogService>().clearCache();
    await _clearUserPrefs(uid);

    // Clean up Hive cache on logout so shared devices don't retain data
    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    await _clearLocalSyncState();

    emit(const AuthState.unauthenticated());
  }

  /// Permanently deletes the currently authenticated user's account,
  /// clears server FCM token, cancels notification pipelines, and cleans local caches.
  /// Returns `null` on success, or an error message string if deletion failed.
  Future<String?> deleteAccount() async {
    final previousState = state;
    emit(const AuthState.loading());

    final uid = FirebaseAuth.instance.currentUser?.uid;

    final result = await _repository.deleteOwnAccount();

    return result.fold(
      (failure) {
        emit(previousState);
        return failure;
      },
      (_) async {
        if (uid != null) {
          try {
            await _repository.unregisterSession(uid: uid, deviceId: _deviceService.getDeviceId());
            await sl<NotificationCubit>().clearToken(uid);
          } catch (_) {}
        }
        unawaited(sl<NotificationBadgeCubit>().stop());
        sl<ActivityLogService>().clearCache();
        await _clearUserPrefs(uid);
        try {
          await Hive.deleteFromDisk();
        } catch (_) {}
        await _clearLocalSyncState();
        emit(const AuthState.unauthenticated());
        return null;
      },
    );
  }


  /// Resets the Cubit back to [AuthState.initial].
  ///
  /// Called by [LoginScreen] immediately after displaying an error snackbar
  /// so that the stale [AuthState.error] cannot re-trigger the snackbar if
  /// the widget tree is rebuilt (e.g. keyboard dismissal, orientation change).
  void reset() => emit(const AuthState.initial());

  @override
  Future<void> close() {
    _authSubscription?.cancel();
    _sessionSubscription?.cancel();
    return super.close();
  }
}
