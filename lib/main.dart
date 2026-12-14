import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'firebase_options.dart';
import 'src/core/quran/quran_service.dart';
import 'src/core/router/app_router.dart';
import 'src/core/service_locator/service_locator.dart';
import 'src/core/notifications/notification_tap_handler.dart';
import 'src/core/theme/cubit/theme_cubit.dart';
import 'src/core/theme/app_theme.dart';
import 'src/core/theme/theme_mode.dart';
import 'src/core/locale/cubit/locale_cubit.dart';

// Master Data â€” Hive & Cubits
import 'src/modules/master_data/data/datasources/local/hive_adapters.dart';
import 'src/modules/master_data/data/datasources/local/master_data_local_datasource.dart';
import 'src/modules/master_data/domain/models/halaqoh_model.dart';
import 'src/modules/master_data/presentation/cubits/guru_cubit.dart';
import 'src/modules/master_data/presentation/cubits/santri_cubit.dart';
import 'src/modules/master_data/presentation/cubits/halaqoh_cubit.dart';
import 'src/modules/master_data/presentation/cubits/halaqoh_state.dart';
import 'src/modules/master_data/presentation/cubits/target_hafalan_cubit.dart';

// Guru Absensi â€” Hive & Sync
import 'src/modules/guru_absensi/data/datasources/local/absensi_hive_adapters.dart';
import 'src/modules/guru_absensi/data/datasources/remote/source/implementation/absensi_sync_service.dart';

// Guru Hafalan â€” Sync
import 'src/modules/guru_hafalan/domain/services/hafalan_sync_service.dart';

// Auth
import 'src/modules/auth/presentation/cubits/auth_cubit.dart';
import 'src/modules/auth/presentation/cubits/auth_state.dart';

// Guru Badal
import 'src/modules/guru_badal/presentation/cubits/badal_session_cubit.dart';

// â”€â”€ FCM Background Message Handler â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// MUST be a top-level function (not inside a class).
// CONSTRAINT: This runs in a SEPARATE BACKGROUND ISOLATE.
// Do NOT use GetIt (sl), Cubits, BuildContext, or any UI code here.
// Firebase is already initialized by the FCM SDK before this is called.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // FCM native SDK handles the OS notification display automatically.
  // No additional action is needed for background/terminated state display.
  // Add any background data-only processing here if required in the future.
}

// â”€â”€ Parallel helper: Android notification channel setup â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// Completely independent of Firebase, Hive, and GetIt.
// Safe to run in parallel with _initHive() and QuranService.
Future<void> _initNotificationChannels() async {
  const absensiChannel = AndroidNotificationChannel(
    'my_halaqoh_absensi',
    'Notifikasi Absensi MyHalaqoh',
    description: 'Notifikasi kehadiran santri dari guru halaqoh.',
    importance: Importance.high,
  );
  const hafalanChannel = AndroidNotificationChannel(
    'my_halaqoh_hafalan',
    'Notifikasi Hafalan MyHalaqoh',
    description: 'Notifikasi setoran hafalan santri dari guru halaqoh.',
    importance: Importance.high,
  );
  const sertifikasiChannel = AndroidNotificationChannel(
    'my_halaqoh_sertifikasi',
    'Notifikasi Sertifikasi Tahfidz MyHalaqoh',
    description:
        'Notifikasi jadwal, hasil, dan kelulusan ujian sertifikasi tahfidz.',
    importance: Importance.high,
  );
  final plugin = FlutterLocalNotificationsPlugin();
  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
  await plugin.initialize(
    initSettings,
    onDidReceiveNotificationResponse: (NotificationResponse response) {
      // Foreground local-notification tap.
      // Writes to the global ValueNotifier so the dashboard widget can navigate.
      final payload = response.payload;
      if (payload == 'absensi') pendingNotificationTab.value = 2;
      if (payload == 'hafalan') pendingNotificationTab.value = 1;
      if (payload == 'sertifikasi')
        pendingNotificationRoute.value = 'sertifikasi';
    },
  );
  final androidImpl = plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  await androidImpl?.createNotificationChannel(absensiChannel);
  await androidImpl?.createNotificationChannel(hafalanChannel);
  await androidImpl?.createNotificationChannel(sertifikasiChannel);
}

void _setupNotificationTapHandlers() {
  FirebaseMessaging.instance.getInitialMessage().then((RemoteMessage? message) {
    if (message != null) {
      _handleRemoteMessageTap(message);
    }
  });

  FirebaseMessaging.onMessageOpenedApp.listen(_handleRemoteMessageTap);

  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    final notification = message.notification;
    if (notification == null) return;

    final type = message.data['type'] as String? ?? '';
    final channelId = type == 'sertifikasi'
        ? 'my_halaqoh_sertifikasi'
        : type == 'hafalan'
        ? 'my_halaqoh_hafalan'
        : 'my_halaqoh_absensi';
    final channelName = type == 'sertifikasi'
        ? 'Notifikasi Sertifikasi Tahfidz MyHalaqoh'
        : type == 'hafalan'
        ? 'Notifikasi Hafalan MyHalaqoh'
        : 'Notifikasi Absensi MyHalaqoh';

    final plugin = FlutterLocalNotificationsPlugin();
    plugin.show(
      notification.hashCode,
      notification.title,
      notification.body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          icon: '@mipmap/ic_launcher',
          importance: Importance.high,
          priority: Priority.high,
          showWhen: true,
        ),
      ),
      payload: type,
    );
  });
}

void _handleRemoteMessageTap(RemoteMessage message) {
  final type = message.data['type'] as String?;
  if (type == 'absensi') {
    pendingNotificationTab.value = 2;
  } else if (type == 'hafalan') {
    pendingNotificationTab.value = 1;
  } else if (type == 'sertifikasi') {
    pendingNotificationRoute.value = 'sertifikasi';
  }
}

// â”€â”€ Parallel helper: Hive initialization â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// Completely independent of Firebase and GetIt.
// Adapters MUST be registered here (before MasterDataLocalDataSource.init()).
// Safe to run in parallel with _initNotificationChannels() and QuranService.
Future<void> _initHive() async {
  await Hive.initFlutter();
  registerMasterDataAdapters();
  registerAbsensiAdapters();
}

void main() async {
  // Preserve the native splash until we explicitly remove it after auth resolves.
  // This eliminates the blank-white frame between the OS launch and the Flutter UI.
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  // â”€â”€ 1. Firebase (MUST be first â€” Firestore, Auth, Messaging all depend on it)
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Register FCM background handler immediately after Firebase init.
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // Register notification-tap handlers as early as possible.
  // These write to the global [pendingNotificationTab] ValueNotifier,
  // which the WaliSantriDashboardWrapperScreen listens to.
  _setupNotificationTapHandlers();

  // â”€â”€ 2. Parallel initialization â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // These three tasks are completely independent of each other:
  //   â€¢ _initNotificationChannels() â€” uses only flutter_local_notifications
  //   â€¢ _initHive()                 â€” uses only hive_flutter
  //   â€¢ QuranService.initialize()   â€” reads assets/data/quran.json via rootBundle
  // Running them concurrently saves ~200â€“400ms vs serial execution.
  await Future.wait([
    _initNotificationChannels(),
    _initHive(),
    QuranService.instance.initialize(),
  ]);

  // â”€â”€ 3. Firebase App Check (fire-and-forget â€” does NOT block startup) â”€â”€â”€â”€â”€â”€
  // App Check tokens are cached locally after the first successful activation.
  // On subsequent cold starts the token is served from cache (near-instant).
  // Making this non-blocking saves 500msâ€“3s on slow networks / first launch.
  // Security is preserved: Firestore Security Rules remain the primary guard.
  // If App Check enforcement is enabled in Firebase Console, all requests
  // automatically include the token once activation resolves in the background.
  // FirebaseAppCheck.instance
  //     .activate(
  //       providerAndroid: kDebugMode
  //           ? AndroidDebugProvider()
  //           : AndroidPlayIntegrityProvider(),
  //       providerApple: kDebugMode
  //           ? AppleDebugProvider()
  //           : AppleAppAttestProvider(),
  //     )
  //     .catchError((Object e) {
  //       debugPrint('[AppCheck] Activation warning: $e');
  //     });

  // â”€â”€ 4. GetIt Dependencies â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // Requires: Firebase (step 1) + Hive adapters registered (step 2).
  // SharedPreferences.getInstance() is called inside initDependencies().
  await initDependencies();

  // â”€â”€ 5. Open Hive Boxes â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // Requires: GetIt ready (step 4) + Hive initialized (step 2).
  // Must run BEFORE runApp() â€” cubits may read Hive cache on first frame.
  await sl<MasterDataLocalDataSource>().init();

  // â”€â”€ 6. Theme & Locale (parallelized) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // Both read from SharedPreferences using different keys â€” safe to run concurrently.
  // Requires: GetIt ready (step 4).
  await Future.wait([
    sl<ThemeCubit>().initialize(),
    sl<LocaleCubit>().initialize(),
  ]);

  // â”€â”€ 7. Sync Services (fire-and-forget) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  // These manage their own lifecycle via connectivity_plus stream listeners.
  // They do NOT need to complete before runApp().
  sl<AbsensiSyncService>().start();
  sl<HafalanSyncService>().start();

  runApp(TranslationProvider(child: MyApp()));
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final _appRouter = AppRouter(sl<AuthCubit>());
  late final _routerConfig = _appRouter.config();

  @override
  void initState() {
    super.initState();
    sl<AuthCubit>().checkAuthStatus();
    pendingNotificationRoute.addListener(_onPendingRouteChanged);
  }

  void _onPendingRouteChanged() {
    _processPendingRoute();
  }

  void _processPendingRoute() {
    final route = pendingNotificationRoute.value;
    if (route == 'sertifikasi') {
      final authState = sl<AuthCubit>().state;
      final isAuthenticated = authState.maybeWhen(
        authenticated: (_) => true,
        orElse: () => false,
      );
      if (isAuthenticated) {
        _appRouter.push(const NotificationListRoute());
        pendingNotificationRoute.value = null;
      }
    }
  }

  @override
  void dispose() {
    pendingNotificationRoute.removeListener(_onPendingRouteChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: sl<ThemeCubit>()),
        BlocProvider.value(value: sl<LocaleCubit>()),
        // Auth Cubit â€” checkAuthStatus() initiated in initState()
        BlocProvider.value(value: sl<AuthCubit>()),
        // Master Data Cubits (shared read layer) — streams are started once
        // centrally in BlocListener<AuthCubit> upon authentication and stopped
        // on logout/eviction to avoid unauthenticated or duplicate reads.
        BlocProvider(create: (_) => sl<GuruCubit>()),
        BlocProvider(create: (_) => sl<SantriCubit>()),
        BlocProvider(create: (_) => sl<HalaqohCubit>()),
        BlocProvider(create: (_) => sl<TargetHafalanCubit>()),
        // Guru Badal — Singleton cubit, persists across all navigations
        BlocProvider.value(value: sl<BadalSessionCubit>()),
      ],
      child: MultiBlocListener(
        listeners: [
          BlocListener<AuthCubit, AuthState>(
            // Only trigger routing when the state genuinely changes type.
            // Without this, Firebase token refreshes re-emit `authenticated`,
            // causing _appRouter.replace() to fire again and wipe the nav stack.
            listenWhen: (previous, current) {
              final wasAuthenticated = previous.maybeWhen(
                authenticated: (_) => true,
                orElse: () => false,
              );
              final isAuthenticated = current.maybeWhen(
                authenticated: (_) => true,
                orElse: () => false,
              );
              final wasUnauthenticated = previous.maybeWhen(
                unauthenticated: () => true,
                orElse: () => false,
              );
              final isUnauthenticated = current.maybeWhen(
                unauthenticated: () => true,
                orElse: () => false,
              );
              final isLoading = current.maybeWhen(
                loading: () => true,
                orElse: () => false,
              );
              final isTerminated = current.maybeWhen(
                terminatedByOtherDevice: (_) => true,
                orElse: () => false,
              );
              // React when crossing authenticated ↔ unauthenticated, terminated, or
              // starting logout/account deletion (authenticated → loading) so active
              // Firestore listeners are stopped BEFORE Firebase Auth signs out.
              return (!wasAuthenticated && isAuthenticated) ||
                  (wasAuthenticated && isLoading) ||
                  (!wasUnauthenticated && isUnauthenticated) ||
                  isTerminated;
            },
            // ── Native Splash Routing & Role-Scoped Master Data Init ────────
            listener: (context, state) {
              state.maybeWhen(
                authenticated: (user) {
                  final programStr = (user.programType == 'T')
                      ? 'takhassus'
                      : 'reguler';

                  if (user.role == 'guru') {
                    // One-shot fetch for curriculum targets (~12 docs, cached in Hive).
                    unawaited(context.read<TargetHafalanCubit>().loadAll());

                    if (user.isBadal) {
                      // Guru Badal needs all gurus (26) + halaqohs (21) for the picker;
                      // santri (~11 docs) are loaded only after picking a target halaqoh.
                      context.read<GuruCubit>().watchAll();
                      context.read<HalaqohCubit>().watchAll();
                      _appRouter.replace(const BadalGuruPickerRoute());
                    } else {
                      // Non-badal Guru: scoped to own guru doc (1) + own halaqoh (1);
                      // HalaqohCubit listener below automatically scopes SantriCubit (~11).
                      context.read<GuruCubit>().watchById(user.linkedDocId);
                      context.read<HalaqohCubit>().watchByGuruId(user.linkedDocId);
                      _appRouter.replace(
                        GuruDashboardWrapperRoute(programType: programStr),
                      );
                    }
                  } else if (user.role == 'santri') {
                    // Wali Santri: strictly scoped to own santri doc (1) + own halaqoh (1)
                    // + one-shot targetHafalan (~12). GuruCubit is unused for Wali Santri.
                    context.read<SantriCubit>().watchById(user.linkedDocId);
                    context.read<HalaqohCubit>().watchBySantriId(user.linkedDocId);
                    unawaited(context.read<TargetHafalanCubit>().loadAll());
                    _appRouter.replace(
                      WaliSantriDashboardWrapperRoute(programType: programStr),
                    );
                  } else {
                    // Unsupported or unknown role — sign out and return to login
                    context.read<AuthCubit>().logout();
                    _appRouter.replaceAll([const LoginRoute()]);
                  }
                  // Remove the native splash immediately after navigation is queued.
                  FlutterNativeSplash.remove();

                  // If app was opened from terminated/cold start via notification tap,
                  // push the target route after the root dashboard route is mounted.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _processPendingRoute();
                  });
                },
                loading: () {
                  // Transitioning out of authenticated (logout / deleteAccount):
                  // tear down master data Firestore listeners before signOut()
                  // revokes permissions.
                  context.read<GuruCubit>().stop();
                  context.read<SantriCubit>().stop();
                  context.read<HalaqohCubit>().stop();
                  context.read<TargetHafalanCubit>().stop();
                },
                unauthenticated: () {
                  context.read<GuruCubit>().stop();
                  context.read<SantriCubit>().stop();
                  context.read<HalaqohCubit>().stop();
                  context.read<TargetHafalanCubit>().stop();
                  sl<BadalSessionCubit>().clearSession();
                  pendingNotificationRoute.value = null;
                  pendingNotificationTab.value = null;
                  if (_appRouter.stack.isNotEmpty &&
                      _appRouter.current.name != LoginRoute.name) {
                    _appRouter.replaceAll([const LoginRoute()]);
                  }
                  FlutterNativeSplash.remove();
                },
                terminatedByOtherDevice: (_) {
                  context.read<GuruCubit>().stop();
                  context.read<SantriCubit>().stop();
                  context.read<HalaqohCubit>().stop();
                  context.read<TargetHafalanCubit>().stop();
                  sl<BadalSessionCubit>().clearSession();
                  pendingNotificationRoute.value = null;
                  pendingNotificationTab.value = null;
                  _appRouter.replaceAll([const LoginRoute()]);
                  FlutterNativeSplash.remove();
                },
                orElse: () {
                  // loading / initial — keep the native splash visible; do nothing.
                },
              );
            },
          ),
          // Automatically scope SantriCubit to the teacher's halaqoh members
          // once HalaqohCubit resolves (saves ~95% santri reads vs watchAll()).
          BlocListener<HalaqohCubit, HalaqohState>(
            listener: (context, halaqohState) {
              halaqohState.maybeWhen(
                loaded: (halaqohList) {
                  final authState = context.read<AuthCubit>().state;
                  authState.maybeWhen(
                    authenticated: (user) {
                      if (user.role != 'guru') return;

                      if (!user.isBadal) {
                        HalaqohModel? myHalaqoh;
                        for (final h in halaqohList) {
                          if (h.guruId == user.linkedDocId) {
                            myHalaqoh = h;
                            break;
                          }
                        }
                        if (myHalaqoh != null) {
                          context.read<SantriCubit>().watchByHalaqohMembers(
                            santriIds: myHalaqoh.santriIds,
                            halaqohId: myHalaqoh.id,
                          );
                        } else {
                          context.read<SantriCubit>().setEmpty();
                        }
                      } else {
                        // If Guru Badal already selected a target halaqoh, keep its
                        // member stream updated if admin modifies santriIds live.
                        final activeTarget = sl<BadalSessionCubit>()
                            .state
                            .maybeWhen(
                              active: (_, targetHalaqoh) => targetHalaqoh,
                              orElse: () => null,
                            );
                        if (activeTarget != null) {
                          HalaqohModel? updated;
                          for (final h in halaqohList) {
                            if (h.id == activeTarget.id) {
                              updated = h;
                              break;
                            }
                          }
                          final effective = updated ?? activeTarget;
                          context.read<SantriCubit>().watchByHalaqohMembers(
                            santriIds: effective.santriIds,
                            halaqohId: effective.id,
                          );
                        }
                      }
                    },
                    orElse: () {},
                  );
                },
                orElse: () {},
              );
            },
          ),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          minTextAdapt: true,
          splitScreenMode: true,
          builder: (context, child) {
            return BlocBuilder<LocaleCubit, LocaleState>(
              builder: (context, localeState) {
                return BlocBuilder<ThemeCubit, ThemeState>(
                  builder: (context, themeState) {
                    final locale = localeState.maybeWhen(
                      loaded: (appLocale) => appLocale.flutterLocale,
                      orElse: () => AppLocale.id.flutterLocale,
                    );
                    return MaterialApp.router(
                      debugShowCheckedModeBanner: false,
                      routerConfig: _routerConfig,
                      locale: locale,
                      supportedLocales: AppLocaleUtils.supportedLocales,
                      localizationsDelegates:
                          GlobalMaterialLocalizations.delegates,
                      theme: AppTheme.light(),
                      darkTheme: AppTheme.dark(),
                      themeMode: themeState.maybeWhen(
                        loaded: (mode) {
                          switch (mode) {
                            case AppThemeMode.light:
                              return ThemeMode.light;
                            case AppThemeMode.dark:
                              return ThemeMode.dark;
                            case AppThemeMode.system:
                              return ThemeMode.system;
                          }
                        },
                        orElse: () => ThemeMode.system,
                      ),
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}
