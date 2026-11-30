import 'package:flutter/material.dart';
import 'support_webview_screen.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const SupportWebViewScreen(
      title: 'Privacy Policy',
      path: '/support/privacy-policy',
    );
  }
}
