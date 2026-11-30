import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../models/category_model.dart';
import '../services/api_service.dart';
import 'dashboard_screen.dart';

class CategoryPreferencesScreen extends StatefulWidget {
  const CategoryPreferencesScreen({super.key});

  @override
  State<CategoryPreferencesScreen> createState() => _CategoryPreferencesScreenState();
}

class _CategoryPreferencesScreenState extends State<CategoryPreferencesScreen> {
  final _selected = <String>[];
  bool _loading = true;
  bool _saving = false;
  String _error = '';
  List<CategoryModel> _categories = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final cats = await ApiService.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = cats;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  Future<void> _onSkip() async {
    Get.offAll(() => const DashboardScreen());
  }

  Future<void> _onContinue() async {
    if (_saving) return;
    final ids = _selected.toList(growable: false);
    if (ids.isEmpty) return;
    setState(() => _saving = true);
    try {
      final res = await ApiService.saveCategoriesPreferences(categoryIds: ids);
      if (!mounted) return;
      if (!res.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res.message.isNotEmpty ? res.message : 'Could not save'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
        setState(() => _saving = false);
        return;
      }
      Get.offAll(() => const DashboardScreen());
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save preferences'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Color _chipColor(int i) {
    const palette = <Color>[
      Color(0xFF6366F1),
      Color(0xFF10B981),
      Color(0xFFF59E0B),
      Color(0xFF3B82F6),
      Color(0xFFEF4444),
      Color(0xFF8B5CF6),
      Color(0xFF14B8A6),
      Color(0xFFEC4899),
    ];
    return palette[i % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: MobileLayout(
            child: Stack(
              children: [
                SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: 24.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(height: 16.h),
                      Row(
                        children: [
                          BackButtonApp(onPressed: () => Get.back()),
                          const Spacer(),
                          TextButton(
                            onPressed: _onSkip,
                            child: Text(
                              'Skip',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                                fontSize: 14.sp,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 18.h),
                      Text(
                        'Choose your categories',
                        style: GoogleFonts.outfit(
                          fontSize: 28.sp,
                          fontWeight: FontWeight.w800,
                          color: context.themeFg,
                        ),
                      ),
                      SizedBox(height: 6.h),
                      Text(
                        'Select the categories you want to see more of. You can change this later too.',
                        style: GoogleFonts.spaceGrotesk(
                          fontSize: 14.sp,
                          height: 1.35,
                          color: context.themeMutedFg,
                        ),
                      ),
                      SizedBox(height: 20.h),
                      if (_error.isNotEmpty) ...[
                        Container(
                          padding: EdgeInsets.all(12.w),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14.r),
                            border: Border.all(
                              color: Colors.red.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                color: Colors.red,
                                size: 18.sp,
                              ),
                              SizedBox(width: 10.w),
                              Expanded(
                                child: Text(
                                  _error,
                                  style: TextStyle(
                                    color: context.themeFg,
                                    fontSize: 12.5.sp,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _load,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 14.h),
                      ],
                      ...List.generate(_categories.length, (i) {
                        final cat = _categories[i];
                        final color = _chipColor(i);
                        final isSelected = _selected.contains(cat.id);
                        final iconUrl = cat.resolvedCategoryIconUrl;
                        return Padding(
                          padding: EdgeInsets.only(bottom: 12.h),
                          child: Material(
                            color: isSelected
                                ? color.withValues(alpha: 0.08)
                                : context.themeSurface,
                            borderRadius: BorderRadius.circular(18.r),
                            child: InkWell(
                              onTap: () => _toggle(cat.id),
                              borderRadius: BorderRadius.circular(18.r),
                              child: Container(
                                padding: EdgeInsets.all(12.w),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18.r),
                                  border: Border.all(
                                    color: isSelected
                                        ? color
                                        : context.themeOutline
                                            .withValues(alpha: 0.55),
                                    width: 1.8,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 56.w,
                                      height: 56.w,
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.12),
                                        borderRadius:
                                            BorderRadius.circular(18.r),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: iconUrl.isNotEmpty
                                          ? Image.network(
                                              iconUrl,
                                              fit: BoxFit.cover,
                                              errorBuilder: (context, error, stackTrace) => Icon(
                                                Icons.grid_view_rounded,
                                                size: 26.sp,
                                                color: color,
                                              ),
                                            )
                                          : Icon(
                                              Icons.grid_view_rounded,
                                              size: 26.sp,
                                              color: color,
                                            ),
                                    ),
                                    SizedBox(width: 14.w),
                                    Expanded(
                                      child: Text(
                                        cat.categoryName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15.sp,
                                          height: 1.2,
                                          fontWeight: FontWeight.w700,
                                          color: context.themeFg,
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 10.w),
                                    AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 160),
                                      width: 28.w,
                                      height: 28.w,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isSelected
                                              ? color
                                              : context.themeOutline
                                                  .withValues(alpha: 0.55),
                                          width: 2,
                                        ),
                                        color: isSelected ? color : Colors.transparent,
                                      ),
                                      child: isSelected
                                          ? Icon(Icons.check,
                                              size: 16.sp,
                                              color: Colors.white)
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                      SizedBox(height: 24.h),
                      GradientButton(
                        label: _saving ? 'Saving...' : 'Continue',
                        onPressed:
                            _selected.isNotEmpty && !_saving ? _onContinue : () {},
                      ),
                      SizedBox(height: 28.h),
                    ],
                  ),
                ),
                if (_loading)
                  Container(
                    color: Theme.of(context)
                        .scaffoldBackgroundColor
                        .withValues(alpha: 0.85),
                    child: Center(
                      child: SizedBox(
                        width: 26.w,
                        height: 26.w,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.primary,
                        ),
                      ),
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
