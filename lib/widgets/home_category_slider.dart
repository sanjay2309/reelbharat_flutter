import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../core/theme/app_colors.dart';
import '../models/category_model.dart';

/// Slider items: category labels from parent (home prepends **All** with blank id). Value = category_name.
class HomeCategorySlider extends StatelessWidget {
  const HomeCategorySlider({
    super.key,
    required this.active,
    required this.onChanged,
    this.categories,
  });

  final String active;
  final ValueChanged<String> onChanged;
  final List<CategoryModel>? categories;

  @override
  Widget build(BuildContext context) {
    final list = <String>[];
    if (categories != null && categories!.isNotEmpty) {
      for (final c in categories!) {
        if (c.categoryName.isNotEmpty) list.add(c.categoryName);
      }
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Row(
        children: list.map((label) {
          final isActive = label == active;
          return Padding(
            padding: EdgeInsets.only(right: 8.w),
            child: Material(
              color: isActive
                  ? null
                  : AppColors.primaryForeground.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(999.r),
              child: InkWell(
                onTap: () => onChanged(label),
                borderRadius: BorderRadius.circular(999.r),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
                  decoration: BoxDecoration(
                    gradient: isActive
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [AppColors.primary, AppColors.primary],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(999.r),
                    border: isActive
                        ? null
                        : Border.all(
                            color: AppColors.primaryForeground.withValues(alpha: 0.1),
                          ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: isActive
                          ? AppColors.primaryForeground
                          : AppColors.primaryForeground.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
