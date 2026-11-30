import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import '../theme/app_colors.dart';
import '../theme/theme_ext.dart';

/// Back button with visible box in both light (grey) and dark (surface) themes.
class BackButtonApp extends StatelessWidget {
  const BackButtonApp({
    super.key,
    this.onPressed,
    this.backgroundColor,
    this.iconColor,
  });

  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = backgroundColor ?? (isDark ? (theme.colorScheme.surfaceContainerHighest ?? context.themeSurface) : AppColors.muted);
    final borderColor = isDark ? theme.colorScheme.outline : null;
    return Material(
      color: boxColor,
      borderRadius: BorderRadius.circular(12.r),
      child: Container(
        decoration: borderColor != null
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: borderColor, width: 1),
              )
            : null,
        child: InkWell(
          onTap: onPressed ?? () => Get.back(),
          borderRadius: BorderRadius.circular(12.r),
          child: SizedBox(
            width: 40.w,
            height: 40.w,
            child: Icon(
              Icons.arrow_back_rounded,
              size: 22.sp,
              color: iconColor ?? context.themeFg,
            ),
          ),
        ),
      ),
    );
  }
}
