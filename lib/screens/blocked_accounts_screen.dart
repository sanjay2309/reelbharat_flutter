import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_colors.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../providers/reels_provider.dart';
import '../services/blocked_users_service.dart';

/// Lets the user review and undo blocks made from the reel feed.
///
/// App Store Review Guideline 1.2 requires a way to block abusive users; an
/// undo path is what keeps that mechanism honest.
class BlockedAccountsScreen extends StatelessWidget {
  const BlockedAccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final onSurface = theme.colorScheme.onSurface;
    final outline = theme.colorScheme.outline.withValues(alpha: 0.2);

    return MobileLayout(
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: theme.scaffoldBackgroundColor,
          elevation: 0,
          leading: const BackButtonApp(),
          title: Text(
            'Blocked Accounts',
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w700,
              color: onSurface,
            ),
          ),
        ),
        body: ListenableBuilder(
          listenable: BlockedUsersService.instance,
          builder: (context, _) {
            final blocked = BlockedUsersService.instance.blocked;
            if (blocked.isEmpty) {
              return Center(
                child: Padding(
                  padding: EdgeInsets.all(32.w),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.block_rounded,
                        size: 48.sp,
                        color: onSurface.withValues(alpha: 0.3),
                      ),
                      SizedBox(height: 16.h),
                      Text(
                        "You haven't blocked anyone",
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
                          color: onSurface,
                        ),
                      ),
                      SizedBox(height: 8.h),
                      Text(
                        'Tap Report on any reel to block the account that '
                        'posted it. Blocked accounts disappear from your feed.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.sp,
                          height: 1.5,
                          color: onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView.separated(
              padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 32.h),
              itemCount: blocked.length,
              separatorBuilder: (_, _) => SizedBox(height: 10.h),
              itemBuilder: (context, i) {
                final user = blocked[i];
                return Container(
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(16.r),
                    border: Border.all(color: outline, width: 2),
                  ),
                  child: ListTile(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 16.w,
                      vertical: 8.h,
                    ),
                    leading: Container(
                      width: 40.w,
                      height: 40.w,
                      decoration: BoxDecoration(
                        color: AppColors.destructive.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      child: Icon(
                        Icons.person_off_rounded,
                        size: 20.sp,
                        color: AppColors.destructive,
                      ),
                    ),
                    title: Text(
                      user.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: onSurface,
                      ),
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        final reels = context.read<ReelsProvider>();
                        await BlockedUsersService.instance.unblock(user.id);
                        if (!context.mounted) return;
                        // Let their reels back into the loaded feed.
                        reels.refreshFilters();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Unblocked ${user.displayName}'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      child: Text(
                        'Unblock',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
