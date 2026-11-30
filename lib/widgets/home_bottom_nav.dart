import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../core/theme/app_colors.dart';

// Icons: Home, Search, Plus, Inbox, Profile — index 0..4
final _navItems = [
  (id: 'home', icon: Icons.home_outlined, label: 'Home'),
  (id: 'search', icon: Icons.search_rounded, label: 'Search'),
  (id: 'create', icon: Icons.add_rounded, label: 'Post'),
  (id: 'inbox', icon: Icons.chat_bubble_outline_rounded, label: 'Inbox'),
  (id: 'profile', icon: Icons.person_outline_rounded, label: 'Profile'),
];

class HomeBottomNav extends StatelessWidget {
  const HomeBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
  });

  final int currentIndex;
  final ValueChanged<int> onTabSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final outline = theme.colorScheme.outline;
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom;
    final effectiveBottom = bottomPad > 0 ? bottomPad : 8.h;

    // Bar height: padding + icon row + optional dot under active tab.
    final barH = 10.h + 52.h + 10.h + effectiveBottom;
    // Use the same height for the whole widget; place the + button inside this bar.
    final stackH = barH;
    final createBottom = effectiveBottom + ((barH - effectiveBottom - 56.h) / 2);

    return SizedBox(
      height: stackH,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: barH,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  decoration: BoxDecoration(
                    color: surface.withValues(alpha: 0.95),
                    border: Border(top: BorderSide(color: outline)),
                  ),
                  padding: EdgeInsets.fromLTRB(8.w, 10.h, 8.w, effectiveBottom),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: _navItems.asMap().entries.map((entry) {
                      final i = entry.key;
                      final item = entry.value;
                      final isActive = i == currentIndex;
                      final isCreate = item.id == 'create';

                      if (isCreate) {
                        return SizedBox(width: 60.w, height: 52.h);
                      }

                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => onTabSelected(i),
                          borderRadius: BorderRadius.circular(8.r),
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 4.h, horizontal: 10.w),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item.icon,
                                  size: 24.sp,
                                  color: isActive
                                      ? AppColors.primary
                                      : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                ),
                                SizedBox(height: 2.h),
                                Text(
                                  item.label,
                                  style: TextStyle(
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w600,
                                    color: isActive
                                        ? AppColors.primary
                                        : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                  ),
                                ),
                                if (isActive)
                                  Container(
                                    margin: EdgeInsets.only(top: 3.h),
                                    width: 4.w,
                                    height: 4.w,
                                    decoration: const BoxDecoration(
                                      color: AppColors.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: createBottom,
            height: 56.h,
            child: Center(
              child: RepaintBoundary(
                child: _CreateNavButton(
                  onTap: () => onTabSelected(2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateNavButton extends StatefulWidget {
  const _CreateNavButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_CreateNavButton> createState() => _CreateNavButtonState();
}

class _CreateNavButtonState extends State<_CreateNavButton>
    with TickerProviderStateMixin {
  late AnimationController _rotateController;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _rotateController = AnimationController(
      duration: const Duration(seconds: 4),
      vsync: this,
    )..repeat(reverse: true);
    _pulseController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _rotateController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (_, __) {
              final t = _pulseController.value;
              final scale = 1.0 + 0.3 * (t < 0.5 ? t * 2 : 2 - t * 2);
              final opacity = 0.4 * (1 - (t < 0.5 ? t * 2 : 2 - t * 2));
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: 56.w,
                  height: 56.w,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16.r),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: opacity),
                      width: 2,
                    ),
                  ),
                ),
              );
            },
          ),
          AnimatedBuilder(
            animation: _rotateController,
            builder: (_, __) {
              return Transform.rotate(
                angle: _rotateController.value * 3.14159 / 2,
                child: Container(
                  width: 56.w,
                  height: 56.w,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.primary, AppColors.primary],
                    ),
                    borderRadius: BorderRadius.circular(16.r),
                    boxShadow: [
                      BoxShadow(
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.15),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(Icons.add_rounded, size: 28.sp, color: AppColors.primaryForeground),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
