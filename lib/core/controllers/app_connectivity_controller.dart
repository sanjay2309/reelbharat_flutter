import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../theme/app_colors.dart';

class AppConnectivityController extends GetxController
    with WidgetsBindingObserver {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _pollTimer;
  bool _watchingStarted = false;
  bool _dialogVisible = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startWatching());
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    _pollTimer?.cancel();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refreshNow();
    }
  }

  Future<void> refreshNow() => _syncStatus();

  Future<void> _startWatching() async {
    if (_watchingStarted) return;
    _watchingStarted = true;
    WidgetsBinding.instance.addObserver(this);
    await _syncStatus();
    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      _handleStatus(results);
    });
    _pollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _syncStatus(),
    );
  }

  Future<void> _syncStatus() async {
    try {
      final results = await _connectivity.checkConnectivity();
      _handleStatus(results);
    } catch (_) {}
  }

  void _handleStatus(List<ConnectivityResult> results) {
    final hasNetwork = results.any(
      (result) => result != ConnectivityResult.none,
    );
    if (!hasNetwork) {
      _showNoInternetPopup();
    } else if (_dialogVisible) {
      _dialogVisible = false;
      if (Get.isDialogOpen == true) {
        Get.back<void>();
      }
    }
  }

  void _showNoInternetPopup() {
    if (_dialogVisible || Get.isDialogOpen == true) return;
    _dialogVisible = true;

    Get.dialog<void>(
      const _NoInternetDialog(),
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.72),
    ).whenComplete(() => _dialogVisible = false);
  }
}

class AppConnectivityWatcher extends StatefulWidget {
  const AppConnectivityWatcher({super.key});

  @override
  State<AppConnectivityWatcher> createState() => _AppConnectivityWatcherState();
}

class _AppConnectivityWatcherState extends State<AppConnectivityWatcher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Get.find<AppConnectivityController>().refreshNow();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class AppConnectivityRouteObserver extends NavigatorObserver {
  void _refresh() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Get.isRegistered<AppConnectivityController>()) {
        Get.find<AppConnectivityController>().refreshNow();
      }
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _refresh();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _refresh();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _refresh();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _refresh();
  }
}

class _NoInternetDialog extends StatefulWidget {
  const _NoInternetDialog();

  @override
  State<_NoInternetDialog> createState() => _NoInternetDialogState();
}

class _NoInternetDialogState extends State<_NoInternetDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulse;
  late final Animation<double> _float;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _pulse = Tween<double>(
      begin: 0.92,
      end: 1.08,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _float = Tween<double>(
      begin: -8,
      end: 8,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(horizontal: 24.w),
        backgroundColor: Colors.transparent,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(0, _float.value),
              child: child,
            );
          },
          child: Container(
            padding: EdgeInsets.fromLTRB(22.w, 24.h, 22.w, 22.h),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(28.r),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.32),
                  blurRadius: 32,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  alignment: Alignment.center,
                  children: [
                    ScaleTransition(
                      scale: _pulse,
                      child: Container(
                        width: 118.w,
                        height: 118.w,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              AppColors.primary.withValues(alpha: 0.24),
                              AppColors.primary.withValues(alpha: 0.04),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: 86.w,
                      height: 86.w,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            AppColors.primaryGradientStart,
                            Color(0xFFFF8A3D),
                          ],
                        ),
                      ),
                      child: Icon(
                        Icons.wifi_off_rounded,
                        color: Colors.white,
                        size: 40.sp,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 18.h),
                Text(
                  'No Internet Connection',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.foreground,
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 8.h),
                Text(
                  'Please check your mobile data or Wi-Fi. We will reconnect automatically.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.mutedForeground,
                    fontSize: 14.sp,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 22.h),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 16.w,
                    vertical: 11.h,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16.w,
                        height: 16.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.primary,
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Text(
                        'Waiting for network...',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
