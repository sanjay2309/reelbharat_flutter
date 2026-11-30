import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../providers/auth_provider.dart';
import '../providers/theme_provider.dart';
import '../utils/home_navigation.dart';
import 'blocked_accounts_screen.dart';
import 'change_password_screen.dart';
import 'intro_screen.dart';

void _showDeleteAccountDialog(BuildContext context) {
  final onSurface = Theme.of(context).colorScheme.onSurface;
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Delete Account', style: TextStyle(color: onSurface)),
      content: Text(
        'Are you sure you want to delete your account? This action cannot be undone and all your data will be permanently removed.',
        style: TextStyle(color: onSurface.withValues(alpha: 0.8)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(ctx).pop();
            final auth = context.read<AuthProvider>();
            final result = await auth.deleteAccount();
            if (!context.mounted) return;
            if (result.success) {
              Get.offAll(() => const IntroScreen());
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(result.message.isNotEmpty ? result.message : 'Could not delete account'),
                  behavior: SnackBarBehavior.floating,
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          child: Text('Delete', style: TextStyle(color: AppColors.destructive, fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final surface = Theme.of(context).colorScheme.surface;
    final outline = Theme.of(context).colorScheme.outline;
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
    return PopScope(
      // Poppable whenever a screen is below: iOS's edge swipe needs
      // that, and Android's Back then pops just as the handler would.
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        goBackOrHome(context);
      },
      child: Scaffold(
      backgroundColor: scaffoldBg,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: scaffoldBg,
        child: SafeArea(
            child: MobileLayout(
              child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 24.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 16.h),
                  Row(
                    children: [
                      BackButtonApp(onPressed: () => goBackOrHome(context)),
                      SizedBox(width: 12.w),
                      Text('Settings', style: TextStyle(fontSize: 20.sp, fontWeight: FontWeight.w700, color: onSurface)),
                    ],
                  ),
                  SizedBox(height: 24.h),
                  Container(
                    padding: EdgeInsets.all(20.w),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(16.r),
                      border: Border.all(color: outline, width: 2),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Appearance', style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: onSurface)),
                        SizedBox(height: 16.h),
                        Consumer<ThemeProvider>(
                          builder: (_, theme, __) => Row(
                            children: [
                              _ThemeChip(label: 'Light', icon: Icons.light_mode_rounded, isSelected: theme.isLight, onTap: () => theme.setThemeMode(ThemeMode.light)),
                              SizedBox(width: 12.w),
                              _ThemeChip(label: 'Dark', icon: Icons.dark_mode_rounded, isSelected: theme.isDark, onTap: () => theme.setThemeMode(ThemeMode.dark)),
                              SizedBox(width: 12.w),
                              _ThemeChip(label: 'System', icon: Icons.settings_brightness_rounded, isSelected: theme.isSystem, onTap: () => theme.setThemeMode(ThemeMode.system)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16.h),
                  Container(
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(16.r),
                      border: Border.all(color: outline, width: 2),
                    ),
                    child: ListTile(
                      onTap: () => Get.to(() => const ChangePasswordScreen()),
                      contentPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
                      leading: Container(
                        width: 40.w,
                        height: 40.w,
                        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12.r)),
                        child: Icon(Icons.lock_reset_rounded, size: 20.sp, color: AppColors.primary),
                      ),
                      title: Text('Change Password', style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600, color: onSurface)),
                      trailing: Icon(Icons.chevron_right_rounded, size: 20.sp, color: onSurface.withValues(alpha: 0.5)),
                    ),
                  ),
                  SizedBox(height: 16.h),
                  Container(
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(16.r),
                      border: Border.all(color: outline, width: 2),
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => const BlockedAccountsScreen(),
                            ),
                          ),
                          contentPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
                          leading: Container(
                            width: 40.w,
                            height: 40.w,
                            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12.r)),
                            child: Icon(Icons.block_rounded, size: 20.sp, color: AppColors.primary),
                          ),
                          title: Text('Blocked Accounts', style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600, color: onSurface)),
                          trailing: Icon(Icons.chevron_right_rounded, size: 20.sp, color: onSurface.withValues(alpha: 0.5)),
                        ),
                        Divider(height: 1, thickness: 1, color: outline),
                        ListTile(
                          onTap: () async {
                            final auth = context.read<AuthProvider>();
                            await auth.logout();
                            if (!context.mounted) return;
                            Get.offAll(() => const IntroScreen());
                          },
                          contentPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
                          leading: Container(
                            width: 40.w,
                            height: 40.w,
                            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12.r)),
                            child: Icon(Icons.logout_rounded, size: 20.sp, color: AppColors.primary),
                          ),
                          title: Text('Log Out', style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600, color: onSurface)),
                          trailing: Icon(Icons.chevron_right_rounded, size: 20.sp, color: onSurface.withValues(alpha: 0.5)),
                        ),
                        Divider(height: 1, thickness: 1, color: outline),
                        ListTile(
                          onTap: () => _showDeleteAccountDialog(context),
                          contentPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
                          leading: Container(
                            width: 40.w,
                            height: 40.w,
                            decoration: BoxDecoration(color: AppColors.destructive.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12.r)),
                            child: Icon(Icons.delete_forever_rounded, size: 20.sp, color: AppColors.destructive),
                          ),
                          title: Text('Delete Account', style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600, color: AppColors.destructive)),
                          trailing: Icon(Icons.chevron_right_rounded, size: 20.sp, color: onSurface.withValues(alpha: 0.5)),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 32.h),
                ],
              ),
            
          ),
        ),
      ),
    ),
      ),
    );
  }
}

class _ThemeChip extends StatelessWidget {
  const _ThemeChip({required this.label, required this.icon, required this.isSelected, required this.onTap});
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final surface = Theme.of(context).colorScheme.surface;
    final outline = Theme.of(context).colorScheme.outline;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 12.h),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary.withValues(alpha: 0.15) : surface,
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(color: isSelected ? AppColors.primary : outline, width: isSelected ? 2 : 1),
          ),
          child: Column(
            children: [
              Icon(icon, size: 24.sp, color: isSelected ? AppColors.primary : onSurface.withValues(alpha: 0.7)),
              SizedBox(height: 6.h),
              Text(label, style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w600, color: isSelected ? AppColors.primary : onSurface)),
            ],
          ),
        ),
      ),
    );
  }
}
