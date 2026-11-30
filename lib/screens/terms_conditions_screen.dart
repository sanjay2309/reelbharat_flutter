import 'package:flutter/material.dart';
import 'support_webview_screen.dart';

class TermsConditionsScreen extends StatelessWidget {
  const TermsConditionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const SupportWebViewScreen(
      title: 'Terms & Conditions',
      path: '/support/terms',
    );
  }
}
