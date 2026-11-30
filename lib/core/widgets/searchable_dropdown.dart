import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_colors.dart';
import '../theme/theme_ext.dart';

/// Searchable dropdown — tap to open sheet with search and list. Use for State/City etc.
class SearchableDropdown<T> extends StatelessWidget {
  const SearchableDropdown({
    super.key,
    required this.items,
    required this.displayString,
    this.value,
    required this.onChanged,
    this.hint = 'Select',
    this.label,
    this.labelStyle,
    this.valueTextStyle,
    this.hintTextStyle,
    this.validator,
    this.enabled = true,
  });

  final List<T> items;
  final String Function(T) displayString;
  final T? value;
  final ValueChanged<T?> onChanged;
  final String hint;
  final String? label;
  final TextStyle? labelStyle;
  final TextStyle? valueTextStyle;
  final TextStyle? hintTextStyle;
  final String? Function(T?)? validator;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(
            label!,
            style:
                labelStyle ??
                GoogleFonts.outfit(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: context.themeFg,
                ),
          ),
          SizedBox(height: 8.h),
        ],
        InkWell(
          onTap: enabled ? () => _openSheet(context) : null,
          borderRadius: BorderRadius.circular(16.r),
          child: InputDecorator(
            decoration: InputDecoration(
              filled: true,
              fillColor: context.themeSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
                borderSide: BorderSide(color: context.themeOutline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
                borderSide: BorderSide(color: context.themeOutline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
                borderSide: BorderSide(color: AppColors.primary, width: 2),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
                borderSide: BorderSide(color: AppColors.destructive),
              ),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 16.w,
                vertical: 16.h,
              ),
              suffixIcon: Icon(
                Icons.arrow_drop_down_rounded,
                size: 24.sp,
                color: context.themeMutedFg,
              ),
            ),
            child: Text(
              value != null ? displayString(value as T) : hint,
              style: value != null
                  ? (valueTextStyle ??
                        TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w500,
                          color: context.themeFg,
                        ))
                  : (hintTextStyle ??
                        TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w400,
                          color: context.themeMutedFg,
                        )),
            ),
          ),
        ),
        if (validator != null)
          Builder(
            builder: (context) {
              final err = validator!(value);
              if (err == null || err.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: EdgeInsets.only(top: 6.h),
                child: Text(
                  err,
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: AppColors.destructive,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  void _openSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SearchableSheet<T>(
        items: items,
        displayString: displayString,
        value: value,
        onSelected: (v) {
          onChanged(v);
          Navigator.of(ctx).pop();
        },
        hint: hint,
      ),
    );
  }
}

class _SearchableSheet<T> extends StatefulWidget {
  const _SearchableSheet({
    required this.items,
    required this.displayString,
    required this.value,
    required this.onSelected,
    required this.hint,
  });

  final List<T> items;
  final String Function(T) displayString;
  final T? value;
  final ValueChanged<T?> onSelected;
  final String hint;

  @override
  State<_SearchableSheet<T>> createState() => _SearchableSheetState<T>();
}

class _SearchableSheetState<T> extends State<_SearchableSheet<T>> {
  late TextEditingController _searchController;
  late List<T> _filtered;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _filtered = List.from(widget.items);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _filter(String q) {
    final lower = q.trim().toLowerCase();
    setState(() {
      if (lower.isEmpty) {
        _filtered = List.from(widget.items);
      } else {
        _filtered = widget.items
            .where((t) => widget.displayString(t).toLowerCase().contains(lower))
            .toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final surface = context.themeSurface;
    final onSurface = context.themeFg;
    final muted = context.themeMutedFg;
    final outline = context.themeOutline;

    return Container(
      height: MediaQuery.of(context).size.height * 0.6,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
        border: Border.all(color: outline),
      ),
      child: Column(
        children: [
          SizedBox(height: 12.h),
          Container(
            width: 40.w,
            height: 4.h,
            decoration: BoxDecoration(
              color: muted.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(2.r),
            ),
          ),
          SizedBox(height: 16.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w),
            child: TextField(
              controller: _searchController,
              onChanged: _filter,
              autofocus: true,
              style: TextStyle(fontSize: 14.sp, color: onSurface),
              decoration: InputDecoration(
                hintText: 'Search ${widget.hint.toLowerCase()}...',
                hintStyle: TextStyle(
                  fontSize: 14.sp,
                  color: muted,
                  backgroundColor: Colors.transparent,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 22.sp,
                  color: muted,
                ),
                filled: true,
                fillColor: surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.r),
                  borderSide: BorderSide(color: outline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.r),
                  borderSide: BorderSide(color: outline),
                ),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 16.w,
                  vertical: 12.h,
                ),
              ),
            ),
          ),
          SizedBox(height: 8.h),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
              itemCount: _filtered.length,
              itemBuilder: (_, i) {
                final item = _filtered[i];
                final isSelected = widget.value != null && widget.value == item;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => widget.onSelected(item),
                    borderRadius: BorderRadius.circular(12.r),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: 14.h,
                        horizontal: 12.w,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.displayString(item),
                              style: TextStyle(
                                fontSize: 14.sp,
                                // Keep selected value style consistent with form fields.
                                fontWeight: FontWeight.w500,
                                color: isSelected
                                    ? AppColors.primary
                                    : onSurface,
                              ),
                            ),
                          ),
                          if (isSelected)
                            Icon(
                              Icons.check_rounded,
                              size: 20.sp,
                              color: AppColors.primary,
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
