import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../models/language_model.dart';
import '../services/api_service.dart';

/// Same data as [LanguageSelectScreen] but as a bottom sheet — avoids full-screen
/// push/pop so AI create flow does not feel like "going back".
Future<LanguageModel?> showLanguagePickerSheet(
  BuildContext context, {
  String title = 'Select language',
}) {
  return showModalBottomSheet<LanguageModel>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _LanguagePickerSheet(title: title),
  );
}

class _LanguagePickerSheet extends StatefulWidget {
  const _LanguagePickerSheet({required this.title});

  final String title;

  @override
  State<_LanguagePickerSheet> createState() => _LanguagePickerSheetState();
}

class _LanguagePickerSheetState extends State<_LanguagePickerSheet> {
  bool _loading = true;
  String _error = '';
  List<LanguageModel> _languages = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final langs = await ApiService.getLanguages();
      if (!mounted) return;
      setState(() {
        _languages = langs;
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

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 8.h),
          Container(
            width: 40.w,
            height: 4.h,
            decoration: BoxDecoration(
              color: context.themeOutline.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(18.w, 12.h, 8.w, 8.h),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w800,
                      color: context.themeFg,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _load,
                  icon: Icon(Icons.refresh_rounded, color: context.themeMutedFg),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: context.themeMutedFg),
                ),
              ],
            ),
          ),
          Flexible(
            child: _loading
                ? Center(
                    child: SizedBox(
                      width: 26.w,
                      height: 26.w,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : _error.isNotEmpty
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20.w),
                          child: Text(
                            _error,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.red,
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : _languages.isEmpty
                        ? Center(
                            child: Text(
                              'No languages found.',
                              style: TextStyle(
                                color: context.themeMutedFg,
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: EdgeInsets.fromLTRB(
                              16.w,
                              0,
                              16.w,
                              16.h + bottom,
                            ),
                            itemCount: _languages.length,
                            separatorBuilder: (_, __) =>
                                SizedBox(height: 10.h),
                            itemBuilder: (context, i) {
                              final l = _languages[i];
                              return Material(
                                color: context.themeSurface,
                                borderRadius: BorderRadius.circular(16.r),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16.r),
                                  onTap: () =>
                                      Navigator.pop(context, l),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 14.w,
                                      vertical: 12.h,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 38.w,
                                          height: 38.w,
                                          decoration: BoxDecoration(
                                            color: AppColors.primary
                                                .withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(12.r),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            l.languageCode.toUpperCase(),
                                            style: TextStyle(
                                              color: AppColors.primary,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.sp,
                                              letterSpacing: 0.6,
                                            ),
                                          ),
                                        ),
                                        SizedBox(width: 12.w),
                                        Expanded(
                                          child: Text(
                                            l.languageName,
                                            style: TextStyle(
                                              color: context.themeFg,
                                              fontSize: 14.sp,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right,
                                          color: context.themeMutedFg,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class LanguageSelectScreen extends StatefulWidget {
  const LanguageSelectScreen({super.key, this.title = 'Select Language'});

  final String title;

  @override
  State<LanguageSelectScreen> createState() => _LanguageSelectScreenState();
}

class _LanguageSelectScreenState extends State<LanguageSelectScreen> {
  bool _loading = true;
  String _error = '';
  List<LanguageModel> _languages = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final langs = await ApiService.getLanguages();
      if (!mounted) return;
      setState(() {
        _languages = langs;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: MobileLayout(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 10.h),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 45.w,
                        child: BackButtonApp(onPressed: () => Get.back()),
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: 18.sp,
                            fontWeight: FontWeight.w700,
                            color: context.themeFg,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _load,
                        icon: Icon(Icons.refresh, color: context.themeMutedFg),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? Center(
                          child: SizedBox(
                            width: 26.w,
                            height: 26.w,
                            child: const CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : _error.isNotEmpty
                          ? Center(
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 20.w),
                                child: Text(
                                  _error,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.red,
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                          : _languages.isEmpty
                              ? Center(
                                  child: Text(
                                    'No languages found.',
                                    style: TextStyle(
                                      color: context.themeMutedFg,
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 16.h),
                                  itemCount: _languages.length,
                                  separatorBuilder: (_, __) => SizedBox(height: 10.h),
                                  itemBuilder: (context, i) {
                                    final l = _languages[i];
                                    return Material(
                                      color: context.themeSurface,
                                      borderRadius: BorderRadius.circular(16.r),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(16.r),
                                        onTap: () => Get.back(result: l),
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 38.w,
                                                height: 38.w,
                                                decoration: BoxDecoration(
                                                  color: AppColors.primary.withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(12.r),
                                                ),
                                                alignment: Alignment.center,
                                                child: Text(
                                                  l.languageCode.toUpperCase(),
                                                  style: TextStyle(
                                                    color: AppColors.primary,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12.sp,
                                                    letterSpacing: 0.6,
                                                  ),
                                                ),
                                              ),
                                              SizedBox(width: 12.w),
                                              Expanded(
                                                child: Text(
                                                  l.languageName,
                                                  style: TextStyle(
                                                    color: context.themeFg,
                                                    fontSize: 14.sp,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              Icon(Icons.chevron_right, color: context.themeMutedFg),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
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

