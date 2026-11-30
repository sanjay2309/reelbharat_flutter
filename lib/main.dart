import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_video_caching/flutter_video_caching.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'core/controllers/app_connectivity_controller.dart';
import 'core/controllers/app_update_controller.dart';
import 'core/controllers/pending_otp_controller.dart';
import 'utils/pending_otp_session.dart';
import 'screens/otp_verification_screen.dart';
import 'core/route_observer.dart';
import 'core/theme/app_theme.dart';
import 'core/notifications/push_notifications_service.dart';
import 'providers/auth_provider.dart';
import 'providers/categories_provider.dart';
import 'providers/my_listings_provider.dart';
import 'providers/notifications_provider.dart';
import 'providers/onboarding_provider.dart';
import 'providers/profile_provider.dart';
import 'providers/reel_detail_provider.dart';
import 'providers/reels_provider.dart';
import 'providers/saved_listings_provider.dart';
import 'providers/states_provider.dart';
import 'providers/subscriptions_provider.dart';
import 'providers/templates_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/reel_upload_overlay_provider.dart';
import 'services/blocked_users_service.dart';
import 'screens/dashboard_screen.dart';
import 'screens/intro_screen.dart';
import 'screens/not_found_screen.dart';
import 'utils/home_navigation.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await PushNotificationsService.ensureInitialized();
  await PushNotificationsService.showRemoteMessage(message);
}

Future<void> main() async {
  // Release builds log nothing: several API logs print response bodies with
  // user data, and debugPrint is not stripped from release builds.
  if (kReleaseMode) debugPrint = (String? message, {int? wrapWidth}) {};
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  Get.put(AppConnectivityController(), permanent: true);
  Get.put(AppUpdateController(), permanent: true);
  Get.put(PendingOtpController(), permanent: true);
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  // Block list must be readable before the first feed frame is built. Local
  // storage only, so it cannot stall startup.
  await BlockedUsersService.instance.load();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  // Read this BEFORE the first frame. If phone verification was interrupted,
  // the OTP screen becomes the app's initial screen — no splash, no IntroScreen
  // flash, and nothing to push after the fact.
  final pendingOtp = await PendingOtpSession.load();
  runApp(ReelbharatApp(pendingOtp: pendingOtp));

  // These must NOT gate the first frame.
  //
  // initFirebaseMessaging() awaits FirebaseMessaging.requestPermission(), which
  // blocks until the user answers the system notification dialog. Awaiting it
  // before runApp() meant the app could not draw anything until that resolved —
  // and when iOS relaunches the app in the background (returning from the
  // Firebase reCAPTCHA round trip) no dialog can be shown, so it never
  // resolved and the app sat on the launch screen forever. That is the "stuck
  // on splash, then it works if I reopen the app" behaviour.
  //
  // VideoProxy.init() starts a local playback proxy and likewise has no
  // business delaying the first frame.
  unawaited(PushNotificationsService.initFirebaseMessaging());
  unawaited(VideoProxy.init());
}

/// cFirst screen: restore user from local; if user_id saved → Home, else Intro (login flow).
class _AuthGate extends StatefulWidget {
  const _AuthGate({this.pendingOtp});

  final PendingOtpSession? pendingOtp;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  late PendingOtpSession? _pendingOtp = widget.pendingOtp;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ThemeProvider>().load();
      context.read<AuthProvider>().loadFromStorage();
    });
  }

  /// Called when the user leaves the restored OTP screen, so this gate stops
  /// rendering it and falls back to the normal first screen.
  void _clearPendingOtp() {
    PendingOtpSession.clear();
    if (mounted) setState(() => _pendingOtp = null);
  }

  @override
  Widget build(BuildContext context) {
    // Phone verification was interrupted — this IS the first screen. Rendering
    // it here rather than pushing it later is what removes the splash /
    // IntroScreen flash the user saw before the OTP screen appeared.
    final pending = _pendingOtp;
    if (pending != null) {
      final reg = pending.registration;
      if (reg != null) {
        return OTPVerificationScreen(
          phone: pending.phone,
          password: reg['password'],
          restoredVerificationId: pending.verificationId,
          onRestoredExit: _clearPendingOtp,
          pendingRegistration: PendingRegistration(
            fullName: reg['fullName'] ?? '',
            mobileNo: reg['mobileNo'] ?? pending.phone,
            password: reg['password'] ?? '',
            userType: reg['userType'] ?? 'individual',
            state: reg['state'] ?? '',
            city: reg['city'] ?? '',
            businessName: reg['businessName'] ?? '',
          ),
        );
      }
      return OTPVerificationScreen(
        phone: pending.phone,
        fromForgotPassword: true,
        restoredVerificationId: pending.verificationId,
        onRestoredExit: _clearPendingOtp,
      );
    }
    return Consumer<AuthProvider>(
      builder: (context, auth, _) {
        if (!auth.isRestored) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return auth.isLoggedIn ? const DashboardScreen() : const IntroScreen();
      },
    );
  }
}

class ReelbharatApp extends StatelessWidget {
  const ReelbharatApp({super.key, this.pendingOtp});

  /// Non-null when the app opened with phone verification still in flight.
  final PendingOtpSession? pendingOtp;

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, child) {
        return MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => ReelsProvider()),
            ChangeNotifierProvider(create: (_) => CategoriesProvider()),
            ChangeNotifierProvider(create: (_) => TemplatesProvider()),
            ChangeNotifierProvider(create: (_) => ProfileProvider()),
            ChangeNotifierProvider(create: (_) => NotificationsProvider()),
            ChangeNotifierProvider(create: (_) => MyListingsProvider()),
            ChangeNotifierProvider(create: (_) => SavedListingsProvider()),
            ChangeNotifierProvider(create: (_) => OnboardingProvider()),
            ChangeNotifierProvider(create: (_) => SubscriptionsProvider()),
            ChangeNotifierProvider(create: (_) => StatesProvider()),
            ChangeNotifierProvider(create: (_) => ReelDetailProvider()),
            ChangeNotifierProvider(create: (_) => ReelUploadOverlayProvider()),
          ],
          child: Consumer<ThemeProvider>(
            builder: (context, themeProvider, _) => GetMaterialApp(
              title: 'ReelBharat',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              themeMode: themeProvider.themeMode,
              navigatorObservers: [
                appRouteObserver,
                AppConnectivityRouteObserver(),
              ],
              builder: (context, child) {
                return Stack(
                  children: [
                    child ?? const SizedBox.shrink(),
                    const AppConnectivityWatcher(),
                    const ReelUploadOverlayBanner(),
                  ],
                );
              },
              initialRoute: '/',
              getPages: [
                GetPage(name: '/', page: () => const IntroScreen()),
                GetPage(
                  name: kHomeDashboardRoute,
                  page: () => const DashboardScreen(initialIndex: 0),
                ),
                GetPage(name: '/404', page: () => const NotFoundScreen()),
              ],
              unknownRoute: GetPage(
                name: '/404',
                page: () => const NotFoundScreen(),
              ),
              home: _AuthGate(pendingOtp: pendingOtp),
            ),
          ),
        );
      },
    );
  }
}
