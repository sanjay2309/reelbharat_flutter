import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../theme/app_colors.dart';

class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isOutlined = false,
    this.borderRadius,
  });

  final String label;
  final VoidCallback onPressed;
  final bool isOutlined;
  /// If null, uses 16.r (default). Use 20.r to match web rounded-2xl.
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    if (isOutlined) {
      return SizedBox(
        width: double.infinity,
        height: 52.h,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            backgroundColor: AppColors.primaryForeground.withValues(alpha: 0.1),
            foregroundColor: AppColors.primaryForeground,
            side: BorderSide(
              color: AppColors.primaryForeground.withValues(alpha: 0.15),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular((borderRadius ?? 16).r),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
    return Container(
      width: double.infinity,
      height: 52.h,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primaryGradientStart,
            Color(0xFFE85D2C),
          ],
        ),
        borderRadius: BorderRadius.circular((borderRadius ?? 16).r),
        boxShadow: [
          BoxShadow(
            color: AppColors.foreground.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular((borderRadius ?? 16).r),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.primaryForeground,
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
