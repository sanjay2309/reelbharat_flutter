import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../core/api/api_constants.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/mobile_layout.dart';
import '../services/api_service.dart';
import '../utils/home_navigation.dart';

class SupportWebViewScreen extends StatefulWidget {
  const SupportWebViewScreen({
    super.key,
    required this.title,
    required this.path,
  });

  final String title;
  /// API path (e.g. `/support/terms`) that returns `data.web_url`.
  final String path;

  @override
  State<SupportWebViewScreen> createState() => _SupportWebViewScreenState();
}

class _SupportWebViewScreenState extends State<SupportWebViewScreen> {
  late final WebViewController _controller;
  int _progress = 0;
  String? _error;
  String? _resolvedUrl;

  /// Our hosted legal and support pages, e.g. https://api.reelbharat.com/pages/terms.
  static final Uri _pagesBase = Uri.parse(
    '${Uri.parse(ApiConstants.baseUrl).origin.replaceAll('http://', 'https://')}/pages/',
  );

  /// Schemes handed to another app; every other scheme is blocked.
  static const Set<String> _externalSchemes = {'https', 'http', 'mailto', 'tel'};

  /// This screen is a document viewer, not a browser. Only our own pages
  /// open inside it: anything under [_pagesBase], plus the exact page this
  /// screen loaded from the API's `web_url` (even on a legacy /support/ path).
  bool _opensInApp(Uri uri) {
    if (uri.scheme != 'https') return false;
    if (uri.host.toLowerCase() == _pagesBase.host &&
        uri.port == _pagesBase.port &&
        uri.path.startsWith(_pagesBase.path)) {
      return true;
    }
    final loaded = Uri.tryParse(_resolvedUrl ?? '');
    return loaded != null &&
        loaded.scheme == 'https' &&
        uri.host.toLowerCase() == loaded.host.toLowerCase() &&
        uri.port == loaded.port &&
        uri.path == loaded.path;
  }

  /// Links to anything else leave the app: web links open in the browser,
  /// mailto: and tel: in Mail and Phone. Applies to every frame, because a
  /// `target="_blank"` link first arrives here as a non-main-frame request.
  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (_opensInApp(uri)) return NavigationDecision.navigate;
    if (_externalSchemes.contains(uri.scheme.toLowerCase())) {
      unawaited(_openOutsideApp(uri));
    }
    return NavigationDecision.prevent;
  }

  Future<void> _openOutsideApp(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // No app can handle it (e.g. no Mail account); stay on this page.
    }
  }

  String _resolveUrl(String raw) {
    var t = raw.trim();
    if (t.isEmpty) {
      // Deterministic fallback if API returned empty or failed
      final origin = Uri.parse(ApiConstants.baseUrl).origin.replaceAll('http://', 'https://');
      if (widget.path.contains('terms')) {
        return '$origin/pages/terms';
      } else if (widget.path.contains('privacy')) {
        return '$origin/pages/privacy-policy';
      }
      return '';
    }

    // Force HTTPS for secure connections (required by iOS App Transport Security)
    if (t.toLowerCase().startsWith('http://')) {
      t = 'https://${t.substring(7)}';
    } else if (!t.toLowerCase().startsWith('https://')) {
      final origin = Uri.parse(ApiConstants.baseUrl).origin.replaceAll('http://', 'https://');
      final p = t.startsWith('/') ? t : '/$t';
      t = '$origin$p';
    }
    return t;
  }

  @override
  void initState() {
    super.initState();
    _controller =
        WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.transparent)
          ..setNavigationDelegate(
            NavigationDelegate(
              onNavigationRequest: _onNavigationRequest,
              onProgress: (p) {
                if (mounted) setState(() => _progress = p.clamp(0, 100));
              },
              onPageStarted: (_) {
                if (mounted) {
                  setState(() {
                    _error = null;
                    _progress = 0;
                  });
                }
              },
              onPageFinished: (_) {
                if (mounted) setState(() => _progress = 100);
              },
              onWebResourceError: (e) {
                // Ignore sub-resource errors (e.g. favicon, images) and cancelled requests
                if (e.isForMainFrame == false) return;
                // NSURLErrorCancelled (-999) occurs on iOS during redirects or reload
                if (e.errorCode == -999 || e.description.contains('-999')) return;

                if (mounted) {
                  setState(() {
                    _error = e.description;
                  });
                }
              },
            ),
          );
    _loadFromApi();
  }

  Future<void> _loadFromApi() async {
    setState(() {
      _error = null;
      _progress = 0;
      _resolvedUrl = null;
    });
    String webUrl = '';
    try {
      webUrl = await ApiService.getSupportWebUrl(widget.path);
    } catch (_) {
      webUrl = '';
    }
    if (!mounted) return;
    final url = _resolveUrl(webUrl);
    if (url.isEmpty) {
      setState(() => _error = 'Could not load page from server');
      return;
    }
    setState(() => _resolvedUrl = url);
    await _controller.loadRequest(Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Poppable whenever a screen is below: iOS's edge swipe needs
      // that, and Android's Back then pops just as the handler would.
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        goBackOrHome(context);
      },
      child: Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: MobileLayout(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24.w).copyWith(
                    top: 16.h,
                    bottom: 8.h,
                  ),
                  child: Row(
                    children: [
                      BackButtonApp(onPressed: () => goBackOrHome(context)),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.w700,
                            color: context.themeFg,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Reload',
                        onPressed: () async {
                          await _loadFromApi();
                        },
                        icon: Icon(
                          Icons.refresh_rounded,
                          color: context.themeMutedFg,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error == null && _progress < 100)
                  LinearProgressIndicator(
                    value: (_progress.clamp(0, 100)) / 100.0,
                    minHeight: 2,
                    backgroundColor: context.themeOutline.withValues(alpha: 0.4),
                    valueColor: const AlwaysStoppedAnimation(AppColors.primary),
                  ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12.w).copyWith(
                      bottom: 12.h,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16.r),
                      child: _error != null
                          ? Container(
                              color: context.themeSurface,
                              padding: EdgeInsets.all(16.w),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.wifi_off_rounded,
                                    size: 40.sp,
                                    color: context.themeMutedFg,
                                  ),
                                  SizedBox(height: 12.h),
                                  Text(
                                    'Could not load page.',
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.w700,
                                      color: context.themeFg,
                                    ),
                                  ),
                                  SizedBox(height: 6.h),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      color: context.themeMutedFg,
                                    ),
                                  ),
                                  SizedBox(height: 14.h),
                                  FilledButton(
                                    onPressed: () async {
                                      await _loadFromApi();
                                    },
                                    child: const Text('Try again'),
                                  ),
                                ],
                              ),
                            )
                          : (_resolvedUrl == null)
                              ? Center(
                                  child: SizedBox(
                                    width: 32.w,
                                    height: 32.w,
                                    child: const CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                )
                              : WebViewWidget(controller: _controller),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

