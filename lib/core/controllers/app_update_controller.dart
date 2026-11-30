import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:in_app_update/in_app_update.dart';

import '../theme/app_colors.dart';

class AppUpdateController extends GetxController {
  bool _checking = false;
  bool _shownThisSession = false;

  Future<void> checkForPlayStoreUpdate() async {
    if (_checking || _shownThisSession) return;
    _checking = true;
    try {
      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability != UpdateAvailability.updateAvailable) {
        return;
      }
      _shownThisSession = true;
      await _showUpdatePopup(info);
    } catch (_) {
      // Play Store update checks are available only on supported Android builds.
    } finally {
      _checking = false;
    }
  }

  Future<void> _showUpdatePopup(AppUpdateInfo info) async {
    if (Get.isDialogOpen == true) return;

    await Get.dialog<void>(
      _UpdateAvailableDialog(
        onUpdate: () async {
          if (Get.isDialogOpen == true) {
            Get.back<void>();
          }
          try {
            if (info.immediateUpdateAllowed) {
              await InAppUpdate.performImmediateUpdate();
              return;
            }
            if (info.flexibleUpdateAllowed) {
              await InAppUpdate.startFlexibleUpdate();
              await InAppUpdate.completeFlexibleUpdate();
            }
          } catch (_) {
            Get.snackbar(
              'Update failed',
              'Please open Play Store and update ReelBharat.',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: AppColors.destructive,
              colorText: Colors.white,
            );
          }
        },
      ),
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.72),
    );
  }
}

class _UpdateAvailableDialog extends StatefulWidget {
  const _UpdateAvailableDialog({required this.onUpdate});

  final Future<void> Function() onUpdate;

  @override
  State<_UpdateAvailableDialog> createState() => _UpdateAvailableDialogState();
}

class _UpdateAvailableDialogState extends State<_UpdateAvailableDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  bool _updating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _scale = Tween<double>(
      begin: 0.96,
      end: 1.06,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _startUpdate() async {
    if (_updating) return;
    setState(() => _updating = true);
    await widget.onUpdate();
    if (mounted) {
      setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(horizontal: 24.w),
        backgroundColor: Colors.transparent,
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
              ScaleTransition(
                scale: _scale,
                child: Container(
                  width: 92.w,
                  height: 92.w,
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
                    Icons.rocket_launch_rounded,
                    color: Colors.white,
                    size: 42.sp,
                  ),
                ),
              ),
              SizedBox(height: 20.h),
              Text(
                'New Update Available',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.foreground,
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                'A fresh version of ReelBharat is ready on Play Store. Update now for the best experience.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.mutedForeground,
                  fontSize: 14.sp,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 22.h),
              SizedBox(
                width: double.infinity,
                height: 52.h,
                child: ElevatedButton(
                  onPressed: _updating ? null : _startUpdate,
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.primary.withValues(
                      alpha: 0.55,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16.r),
                    ),
                  ),
                  child: _updating
                      ? SizedBox(
                          width: 20.w,
                          height: 20.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Update Now',
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
