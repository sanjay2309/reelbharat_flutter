import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../core/api/api_constants.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../models/reel_model.dart';
import '../providers/auth_provider.dart';
import '../providers/reel_detail_provider.dart';
import '../providers/reels_provider.dart';
import '../providers/saved_listings_provider.dart';
import '../services/api_service.dart';
import '../utils/date_format_utils.dart';
import '../utils/listing_display.dart';
import '../utils/video_playback_helper.dart'
    show prefetchReelVideoCache, reelVideoController, reelVideoControllerDirect;
import '../utils/video_size_utils.dart';
import '../utils/video_url_utils.dart';
import '../core/widgets/mobile_layout.dart';
import 'chat_detail_screen.dart';
import 'dashboard_screen.dart';


/// True when [ownerUserId] is the signed-in user: the server refuses to start
/// a chat on your own listing, so the chat button explains that instead.
bool _isOwnListing(BuildContext context, int ownerUserId) {
  final me = int.tryParse(context.read<AuthProvider>().user?.id.trim() ?? '');
  return me != null && me > 0 && me == ownerUserId;
}

void _showOwnListingNotice(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('This is your own listing. Buyers can chat with you here.'),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

bool _listingDetailIsReelTypeGroup(String groupName) {
  final n = groupName.trim().toLowerCase().replaceAll('_', ' ');
  return n.contains('reel type');
}

/// Extracts the contact/mobile number from the listing's category fields.
/// Returns null if no matching field is found.
String? _listingDetailMobileFromFields(ReelModel? d) {
  if (d == null) return null;
  const contactKeywords = [
    'contact', 'contact number', 'mobile', 'phone', 'phone number', 'whatsapp',
    'संपर्क', 'सम्पर्क', 'मोबाइल', 'मोबाईल', 'फ़ोन',
    'कॉन्टैक्ट', 'कॉन्टैक्ट नंबर', 'कॉन्टेक्ट', 'कॉन्टेक्ट नंबर',
    'સંપર્ક', 'મોબાઇલ', 'મોબાઈલ', 'ફોન',
    'કોન્ટેક્ટ', 'કૉન્ટૅક્ટ', 'કોન-ટેક્ટ',
  ];

  String? pick(Iterable<ReelFieldValue> fields) {
    for (final f in fields) {
      final label = f.fieldLabel.trim().toLowerCase();
      final value = f.fieldValue.trim();
      if (value.isEmpty) continue;
      if (contactKeywords.any((kw) => label.contains(kw))) {
        final digits = value.replaceAll(RegExp(r'[^\d+]'), '');
        if (digits.isNotEmpty) return digits;
      }
    }
    return null;
  }

  // Try grouped fields first, then flat list.
  for (final g in d.reelFieldsGrouped) {
    final result = pick(g.fields);
    if (result != null) return result;
  }
  return pick(d.reelFields);
}

bool _listingDetailSkipMergedField(ReelFieldValue f) {
  final label = f.fieldLabel.trim().toLowerCase();
  return f.fieldId == 101 ||
      f.fieldId == 102 ||
      f.fieldId == 103 ||
      f.fieldId == 107 ||
      label == 'title' ||
      label == 'name' ||
      label == 'location' ||
      label == 'price' ||
      label == 'description' ||
      (label.contains('business') && label.contains('title'));
}

String _listingDetailDisplayTitle(ReelModel? d, String? widgetTitle) {
  String? pickFromFields(Iterable<ReelFieldValue> fields) {
    for (final f in fields) {
      final l = f.fieldLabel.trim().toLowerCase();
      final v = f.fieldValue.trim();
      if (v.isEmpty) continue;
      if ((l.contains('business') && l.contains('title')) ||
          l.contains('business name') ||
          (l.contains('title') &&
              !l.contains('reel') &&
              !l.contains('user'))) {
        return v;
      }
    }
    return null;
  }

  if (d != null) {
    for (final g in d.reelFieldsGrouped) {
      if (_listingDetailIsReelTypeGroup(g.group)) continue;
      final picked = pickFromFields(g.fields);
      if (picked != null) return picked;
    }
    final flat = pickFromFields(d.reelFields);
    if (flat != null) return flat;
  }

  final fallback = (d?.reelTitle ?? widgetTitle ?? '').trim();
  return fallback.isEmpty ? 'Listing' : fallback;
}

bool _listingDetailDescriptionLooksLikeFieldDump(String description) {
  return _descriptionKvRows(description).length >= 3;
}

List<({String label, String value})> _descriptionKvRows(String description) {
  final lines = description
      .split(RegExp(r'[\r\n]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final out = <({String label, String value})>[];
  for (final line in lines) {
    final idx = line.indexOf(':');
    if (idx <= 0 || idx >= line.length - 1) continue;
    final k = line.substring(0, idx).trim();
    final v = line.substring(idx + 1).trim();
    if (k.isEmpty || v.isEmpty) continue;
    out.add((label: k, value: v));
  }
  return out;
}

class _ListingDetailKvEntry {
  const _ListingDetailKvEntry({
    required this.label,
    required this.value,
    this.multiline = false,
  });

  final String label;
  final String value;
  final bool multiline;
}

/// API labels sometimes already end with `:` — avoid `Label::` in UI.
String _listingDetailLabelText(String raw) {
  var s = raw.trim();
  while (s.endsWith(':') || s.endsWith('：')) {
    s = s.substring(0, s.length - 1).trim();
  }
  return s;
}

double _listingDetailLabelColumnWidth(
  BuildContext context,
  List<_ListingDetailKvEntry> entries,
  double maxRowWidth,
) {
  final style = TextStyle(
    fontSize: 12.5.sp,
    fontWeight: FontWeight.w600,
  );
  var maxW = 0.0;
  final cap = maxRowWidth * 0.46;
  for (final e in entries) {
    final label = _listingDetailLabelText(e.label);
    if (label.isEmpty) continue;
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      maxLines: 2,
      textDirection: Directionality.of(context),
    )..layout(maxWidth: cap);
    if (painter.width > maxW) maxW = painter.width;
  }
  return maxW.clamp(112.w, cap);
}

List<_ListingDetailKvEntry> _listingDetailEntriesFromReel({
  required ReelModel? detail,
  required String priceStr,
  required String listedOn,
  required String description,
  required bool showDescriptionText,
  required List<({String label, String value})> descriptionRows,
}) {
  final out = <_ListingDetailKvEntry>[];

  if (hasListingPriceText(priceStr)) {
    out.add(_ListingDetailKvEntry(label: 'Price', value: priceStr));
  }
  if (listedOn.trim().isNotEmpty) {
    out.add(_ListingDetailKvEntry(label: 'Listed on', value: listedOn.trim()));
  }
  if (showDescriptionText) {
    out.add(
      _ListingDetailKvEntry(
        label: 'Description',
        value: description,
        multiline: true,
      ),
    );
  } else {
    for (final r in descriptionRows) {
      out.add(
        _ListingDetailKvEntry(
          label: r.label,
          value: r.value,
          multiline: true,
        ),
      );
    }
  }

  final grouped = (detail?.reelFieldsGrouped ?? const [])
      .where((g) => !_listingDetailIsReelTypeGroup(g.group))
      .toList();
  for (final g in grouped) {
    final fields = List<ReelFieldValue>.from(g.fields)
      ..sort((a, b) => a.ordering.compareTo(b.ordering));
    for (final f in fields) {
      final label = f.fieldLabel.trim();
      final value = f.fieldValue.trim();
      if (label.isEmpty ||
          value.isEmpty ||
          _listingDetailSkipMergedField(f)) {
        continue;
      }
      final multiline = value.length > 48 || value.contains('\n');
      out.add(
        _ListingDetailKvEntry(
          label: label,
          value: value,
          multiline: multiline,
        ),
      );
    }
  }
  return out;
}

/// Label + colon column aligned across all rows (screenshot layout).
Widget _listingDetailAlignedKvList(
  BuildContext context,
  List<_ListingDetailKvEntry> entries,
) {
  if (entries.isEmpty) return const SizedBox.shrink();

  return LayoutBuilder(
    builder: (context, constraints) {
      final labelW = _listingDetailLabelColumnWidth(
        context,
        entries,
        constraints.maxWidth,
      );
      final labelStyle = TextStyle(
        fontSize: 12.5.sp,
        fontWeight: FontWeight.w600,
        color: context.themeMutedFg,
        height: 1.25,
      );
      final valueStyle = TextStyle(
        fontSize: 13.5.sp,
        fontWeight: FontWeight.w700,
        color: context.themeFg,
        height: 1.35,
      );

      // SS layout: label (left) | colon column (center, aligned) | value (right).
      final colonColW = 14.w;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in entries) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: labelW,
                  child: Text(
                    _listingDetailLabelText(e.label),
                    maxLines: 3,
                    textAlign: TextAlign.left,
                    style: labelStyle,
                  ),
                ),
                SizedBox(
                  width: colonColW,
                  child: Text(
                    ':',
                    textAlign: TextAlign.center,
                    style: labelStyle,
                  ),
                ),
                SizedBox(width: 6.w),
                Expanded(
                  child: Text(
                    e.value.trim(),
                    style: valueStyle,
                    maxLines: e.multiline ? null : 4,
                    overflow: e.multiline
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
          ],
        ],
      );
    },
  );
}

/// Title strip: white 50% bg, black bold centered text.
Widget _listingDetailReelTitleStrip(String title) {
  final t = title.trim();
  if (t.isEmpty) return const SizedBox.shrink();
  return Container(
    width: double.infinity,
    padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 7.h),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.5),
    ),
    child: Text(
      t,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 27.sp,
        fontWeight: FontWeight.w800,
        color: Colors.black,
        height: 1.18,
      ),
    ),
  );
}

Widget _listingDetailSectionCard(
  BuildContext context, {
  required String title,
  required IconData icon,
  required List<Widget> children,
}) {
  return Container(
    padding: EdgeInsets.all(16.w),
    decoration: BoxDecoration(
      color: context.themeSurface,
      borderRadius: BorderRadius.circular(18.r),
      border: Border.all(color: context.themeOutline, width: 1.5),
      boxShadow: [
        BoxShadow(
          color: context.themeFg.withValues(alpha: 0.05),
          blurRadius: 14,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 28.w,
              height: 28.w,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8.r),
              ),
              child: Icon(icon, size: 16.sp, color: AppColors.primary),
            ),
            SizedBox(width: 8.w),
            Text(
              title,
              style: GoogleFonts.outfit(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: context.themeFg,
              ),
            ),
          ],
        ),
        SizedBox(height: 12.h),
        ...children,
      ],
    ),
  );
}

class ListingDetailScreen extends StatefulWidget {
  const ListingDetailScreen({
    super.key,
    required this.id,
    this.videoUrl,
    this.thumbnailUrl,
    this.title,
    this.location,
    this.price,
    this.seller,
    this.time,

    /// Listing owner's `user_id` for [ApiService.getReelDetail] (`receiver_id` in chat flow).
    this.sellerUserId,
    this.preferPassedVideoUrl = false,
  });

  final String id;
  final String? videoUrl;

  /// Feed `thumbUrl` (optional) — shown until detail API fills [ReelModel.reel_thumb].
  final String? thumbnailUrl;
  final String? title;
  final String? location;
  final String? price;
  final String? seller;
  final String? time;
  final String? sellerUserId;
  /// When true, honor [videoUrl] from navigation source if provided.
  final bool preferPassedVideoUrl;

  @override
  State<ListingDetailScreen> createState() => _ListingDetailScreenState();
}

class _ListingDetailScreenState extends State<ListingDetailScreen> {
  int? _likesOverride;
  int? _savesOverride;
  int? _sharesOverride;
  bool? _likedOverride;
  bool? _savedOverride;
  bool _shareInProgress = false;
  String? _detailRequestedKey;
  String? _viewSubmittedKey;
  bool _viewSubmitInProgress = false;

  @override
  void initState() {
    super.initState();
    final passed = normalizeVideoUrl(widget.videoUrl ?? '');
    if (passed.isNotEmpty) prefetchReelVideoCache(passed);
  }

  @override
  void didUpdateWidget(ListingDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _detailRequestedKey = null;
      _viewSubmittedKey = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final key = '${widget.id}|${widget.sellerUserId ?? ''}';
    if (_detailRequestedKey == key) return;
    _detailRequestedKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if ('${widget.id}|${widget.sellerUserId ?? ''}' != key) return;
      context.read<ReelDetailProvider>().load(
        widget.id,
        listingOwnerUserId: widget.sellerUserId,
      );
      _submitViewCountOnce();
    });
  }

  Future<void> _submitViewCountOnce() async {
    final key = '${widget.id}|${widget.sellerUserId ?? ''}';
    if (_viewSubmittedKey == key) return;
    if (_viewSubmitInProgress) return;

    final reelId = int.tryParse(widget.id) ?? 0;
    if (reelId <= 0) return;
    _viewSubmitInProgress = true;
    try {
      ({bool success, String message}) result = (success: false, message: '');
      for (var attempt = 0; attempt < 2 && !result.success; attempt++) {
        final userId = context.read<AuthProvider>().user?.id ?? '';
        result = await ApiService.reelViewCount(reelId, userId: userId);
        if (!result.success && attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
      }
      if (result.success) {
        _viewSubmittedKey = key;
      }
    } catch (_) {
      // keep unset so next entry can retry
    } finally {
      _viewSubmitInProgress = false;
    }
  }

  void _goHome() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Get.offAll(() => const DashboardScreen(initialIndex: 0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailProvider = context.watch<ReelDetailProvider>();
    final ReelModel? d = detailProvider.detail;
    final loading = detailProvider.loading;
    final title = _listingDetailDisplayTitle(d, widget.title);
    final priceStr = formatReelPriceForDisplay(d?.price ?? widget.price);
    // Seller name should be dynamic from passed params (home/search/saved listings).
    final seller = (widget.seller ?? '').trim().isNotEmpty
        ? widget.seller!.trim()
        : ((d?.fullName ?? '').trim().isNotEmpty
              ? d!.fullName!.trim()
              : 'Seller');
    final sellerInitial = seller.trim().isNotEmpty
        ? seller.trim()[0].toUpperCase()
        : 'S';
    final rawDate = d?.createdDate?.trim() ?? '';
    final time = rawDate.isEmpty
        ? (widget.time ?? '—')
        : formatAppDateTime(d!.createdDate);
    final description = (d?.description ?? '').trim();
    final descriptionRows = _descriptionKvRows(description);
    final showDescriptionText =
        description.isNotEmpty &&
        descriptionRows.isEmpty &&
        !_listingDetailDescriptionLooksLikeFieldDump(description);
    final detailEntries = _listingDetailEntriesFromReel(
      detail: d,
      priceStr: priceStr,
      listedOn: time,
      description: description,
      showDescriptionText: showDescriptionText,
      descriptionRows: descriptionRows,
    );
    // Video source:
    // - From Home -> Detail, keep passed URL to avoid API URL mismatch on some devices.
    // - Else keep existing behavior (detail API first, then passed fallback).
    final rawVideo = widget.preferPassedVideoUrl
        ? ((widget.videoUrl?.trim().isNotEmpty ?? false)
              ? widget.videoUrl!
              : (d?.videoUrl ?? ''))
        : (d?.videoUrl ?? widget.videoUrl ?? '');
    // Empty means "this listing has no video" — show the poster instead of
    // substituting someone else's stock footage.
    final videoUrl = rawVideo.isNotEmpty ? normalizeVideoUrl(rawVideo) : '';
    final detailThumb = ApiConstants.profilePhotoUrl(d?.reelThumb);
    final thumbForPlayer = detailThumb.isNotEmpty
        ? detailThumb
        : (widget.thumbnailUrl ?? '').trim();
    final scriptRaw = d?.script;
    final scriptForPlayer = (scriptRaw != null && scriptRaw.trim().isNotEmpty)
        ? scriptRaw
        : null;
    // Prefer the mobile from listing's category fields (what the seller entered
    // in the form) over the profile-level mobile_no.
    final sellerMobile = _listingDetailMobileFromFields(d) ??
        (d?.mobileNo ?? '').trim().replaceAll(RegExp(r'[^\d+]'), '');

    final baseLikes = d?.totalLike ?? 0;
    final baseSaves = d?.saveCount ?? 0;
    final baseShares = d?.totalShare ?? 0;
    final liked = _likedOverride ?? (d?.isLike == 1);
    final saved = _savedOverride ?? (d?.isSave == 1);
    final likes = _likesOverride ?? baseLikes;
    final saves = _savesOverride ?? baseSaves;
    final shares = _sharesOverride ?? baseShares;

    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;

    if (loading && d == null && widget.title == null) {
      return PopScope(
        // Poppable whenever a screen is below: iOS's edge swipe needs
        // that, and Android's Back then pops just as the handler would.
        canPop: Navigator.of(context).canPop(),
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          _goHome();
        },
        child: Scaffold(
          backgroundColor: scaffoldBg,
          body: Container(
            width: double.infinity,
            height: double.infinity,
            color: scaffoldBg,
            child: SafeArea(
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),
          ),
        ),
      );
    }

    return PopScope(
      // Poppable whenever a screen is below: iOS's edge swipe needs
      // that, and Android's Back then pops just as the handler would.
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _goHome();
      },
      child: Scaffold(
        backgroundColor: scaffoldBg,
        body: Container(
          width: double.infinity,
          height: double.infinity,
          color: scaffoldBg,
          child: SafeArea(
            child: Center(
              child: MobileLayout(
                backgroundColor: scaffoldBg,
                child: Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Video + details scroll
                        Expanded(
                          child: SingleChildScrollView(
                            padding: EdgeInsets.zero,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Video: portrait frame (9:16, height = width × 16/9); clamp so details stay scrollable.
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final w =
                                        constraints.maxWidth.isFinite &&
                                            constraints.maxWidth > 0
                                        ? constraints.maxWidth
                                        : MediaQuery.sizeOf(context).width;
                                    final targetH = w * 16 / 9;
                                    final h = targetH.clamp(280.h, 0.72.sh);
                                    return SizedBox(
                                      width: w,
                                      height: h,
                                      child: ClipRect(
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            // Only mount the player when there
                                            // is something to play. With an
                                            // empty url _initVideo sets _error
                                            // and renders a retry card, which
                                            // would now show on every listing
                                            // that simply has no video.
                                            if (videoUrl.isNotEmpty)
                                              _DetailVideoPlayer(
                                                key: ValueKey<String>(videoUrl),
                                                videoUrl: videoUrl,
                                                thumbUrl: thumbForPlayer,
                                                script: scriptForPlayer,
                                                id: widget.id,
                                                sellerUserId: widget.sellerUserId,
                                                detailOwnerUserId:
                                                    (d?.userId ?? '').trim().isNotEmpty
                                                        ? d!.userId.trim()
                                                        : null,
                                                seller: seller,
                                                title: title,
                                                sellerMobile: sellerMobile,
                                              )
                                            else
                                              Positioned.fill(
                                                child: thumbForPlayer.isNotEmpty
                                                    ? CachedNetworkImage(
                                                        imageUrl: thumbForPlayer,
                                                        fit: BoxFit.cover,
                                                        errorWidget: (_, __, ___) =>
                                                            const ColoredBox(
                                                              color: Colors.black,
                                                            ),
                                                      )
                                                    : const ColoredBox(
                                                        color: Colors.black,
                                                      ),
                                              ),
                                            Positioned(
                                              left: 0,
                                              right: 0,
                                              top:
                                                  68 +
                                                  MediaQuery.of(
                                                    context,
                                                  ).padding.top,
                                              child: IgnorePointer(
                                                child:
                                                    _listingDetailReelTitleStrip(
                                                  title,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                // Details
                                Padding(
                                  padding: EdgeInsets.all(24.w),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _listingDetailSectionCard(
                                        context,
                                        title: 'Description',
                                        icon: Icons.description_outlined,
                                        children: [
                                          _listingDetailAlignedKvList(
                                            context,
                                            detailEntries,
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: 16.h),
                                      Container(
                                        padding: EdgeInsets.all(16.w),
                                        decoration: BoxDecoration(
                                          color: context.themeSurface,
                                          borderRadius: BorderRadius.circular(
                                            16.r,
                                          ),
                                          border: Border.all(
                                            color: context.themeOutline,
                                            width: 2,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 48.w,
                                              height: 48.w,
                                              decoration: BoxDecoration(
                                                gradient: const LinearGradient(
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                  colors: [
                                                    AppColors.primary,
                                                    AppColors.primary,
                                                  ],
                                                ),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Center(
                                                child: Text(
                                                  sellerInitial,
                                                  style: TextStyle(
                                                    fontSize: 16.sp,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors
                                                        .primaryForeground,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            SizedBox(width: 12.w),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    seller,
                                                    style: TextStyle(
                                                      fontSize: 16.sp,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: context.themeFg,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      SizedBox(height: 24.h),
                                     /* Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () {
                                                final reelId =
                                                    int.tryParse(widget.id) ??
                                                    0;
                                                // Listing owner: GET reel detail `user_id` → chat `receiver_id`.
                                                final ownerFromDetail =
                                                    (d?.userId ?? '').trim();
                                                final ownerFallback =
                                                    (widget.sellerUserId ?? '')
                                                        .trim();
                                                final receiverId =
                                                    int.tryParse(
                                                      ownerFromDetail.isNotEmpty
                                                          ? ownerFromDetail
                                                          : ownerFallback,
                                                    ) ??
                                                    0;
                                                if (reelId <= 0 ||
                                                    receiverId <= 0) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    const SnackBar(
                                                      content: Text(
                                                        'Chat not available',
                                                      ),
                                                      behavior: SnackBarBehavior
                                                          .floating,
                                                    ),
                                                  );
                                                  return;
                                                }
                                                if (_isOwnListing(
                                                  context,
                                                  receiverId,
                                                )) {
                                                  _showOwnListingNotice(
                                                    context,
                                                  );
                                                  return;
                                                }
                                                Get.to(
                                                  () => ChatDetailScreen(
                                                    reelId: reelId,
                                                    receiverId: receiverId,
                                                    receiverName: seller,
                                                    reelTitle: title,
                                                  ),
                                                );
                                              },
                                              icon: Icon(
                                                Icons
                                                    .chat_bubble_outline_rounded,
                                                size: 20.sp,
                                              ),
                                              label: Text(
                                                'Chat',
                                                style: TextStyle(
                                                  fontSize: 14.sp,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor:
                                                    context.themeFg,
                                                side: BorderSide(
                                                  color: context.themeOutline,
                                                  width: 2,
                                                ),
                                                padding: EdgeInsets.symmetric(
                                                  vertical: 16.h,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        16.r,
                                                      ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          SizedBox(width: 12.w),
                                          Expanded(
                                            child: Opacity(
                                              opacity: sellerMobile.isEmpty
                                                  ? 0.6
                                                  : 1,
                                              child: Container(
                                                height: 52.h,
                                                decoration: BoxDecoration(
                                                  gradient:
                                                      const LinearGradient(
                                                        begin:
                                                            Alignment.topLeft,
                                                        end: Alignment
                                                            .bottomRight,
                                                        colors: [
                                                          AppColors.primary,
                                                          AppColors.primary,
                                                        ],
                                                      ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        16.r,
                                                      ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: context.themeFg
                                                          .withValues(
                                                            alpha: 0.15,
                                                          ),
                                                      blurRadius: 12,
                                                      offset: const Offset(
                                                        0,
                                                        8,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                child: Material(
                                                  color: Colors.transparent,
                                                  child: InkWell(
                                                    onTap: () async {
                                                      if (sellerMobile
                                                          .isEmpty) {
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        ).showSnackBar(
                                                          const SnackBar(
                                                            content: Text(
                                                              'Seller contact not available',
                                                            ),
                                                            behavior:
                                                                SnackBarBehavior
                                                                    .floating,
                                                          ),
                                                        );
                                                        return;
                                                      }
                                                      final tel =
                                                          sellerMobile.length ==
                                                              10
                                                          ? 'tel:+91$sellerMobile'
                                                          : sellerMobile
                                                                .startsWith('+')
                                                          ? 'tel:$sellerMobile'
                                                          : 'tel:+91$sellerMobile';
                                                      final uri = Uri.parse(
                                                        tel,
                                                      );
                                                      if (await canLaunchUrl(
                                                        uri,
                                                      )) {
                                                        await launchUrl(
                                                          uri,
                                                          mode: LaunchMode
                                                              .externalApplication,
                                                        );
                                                      }
                                                    },
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          16.r,
                                                        ),
                                                    child: Center(
                                                      child: Row(
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .center,
                                                        children: [
                                                          Icon(
                                                            Icons.phone_rounded,
                                                            size: 20.sp,
                                                            color: AppColors
                                                                .primaryForeground,
                                                          ),
                                                          SizedBox(width: 8.w),
                                                          Text(
                                                            'Call Seller',
                                                            style: TextStyle(
                                                              fontSize: 14.sp,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: AppColors
                                                                  .primaryForeground,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),*/
                                      SizedBox(height: 32.h),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Fixed chrome over video: app bar + home-style title strip.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: Material(
                        type: MaterialType.transparency,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16.w,
                                  vertical: 12.h,
                                ),
                                child: Row(
                                  children: [
                                    BackButtonApp(
                                      backgroundColor: Colors.white.withValues(
                                        alpha: 0.12,
                                      ),
                                      iconColor: Colors.white,
                                      onPressed: _goHome,
                                    ),
                                    const Spacer(),
                                    _IconBtn(
                                      icon: liked
                                          ? Icons.favorite
                                          : Icons.favorite_border,
                                      color: liked
                                          ? AppColors.destructive
                                          : Colors.white,
                                      onTap: () =>
                                          _onToggleLike(liked, likes),
                                    ),
                                    SizedBox(width: 8.w),
                                    _IconBtn(
                                      icon: saved
                                          ? Icons.bookmark_rounded
                                          : Icons.bookmark_border_rounded,
                                      color: saved
                                          ? AppColors.primary
                                          : Colors.white,
                                      onTap: () =>
                                          _onToggleSave(saved, saves),
                                    ),
                                    SizedBox(width: 8.w),
                                    _IconBtn(
                                      icon: Icons.share_rounded,
                                      color: Colors.white,
                                      onTap: _shareInProgress
                                          ? null
                                          : () => _onShare(
                                              shares,
                                              videoUrl,
                                              title,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _onToggleLike(bool currentlyLiked, int currentLikes) async {
    final detail = context.read<ReelDetailProvider>().detail;
    final userId = context.read<AuthProvider>().user?.id ?? '';
    final reelId = int.tryParse(detail?.id ?? widget.id) ?? 0;
    if (userId.isEmpty || reelId == 0) return;
    final willBeLiked = !currentlyLiked;
    final nextLikes = willBeLiked
        ? currentLikes + 1
        : (currentLikes - 1).clamp(0, 0x7fffffff);
    setState(() {
      _likedOverride = willBeLiked;
      _likesOverride = nextLikes;
    });
    try {
      await ApiService.likeCount(userId, reelId, isLike: willBeLiked);
    } catch (_) {}
  }

  Future<void> _onToggleSave(bool currentlySaved, int currentSaves) async {
    final detail = context.read<ReelDetailProvider>().detail;
    final userId = context.read<AuthProvider>().user?.id ?? '';
    final reelId = int.tryParse(detail?.id ?? widget.id) ?? 0;
    if (userId.isEmpty || reelId == 0) return;
    final willBeSaved = !currentlySaved;
    final nextSaves = willBeSaved
        ? currentSaves + 1
        : (currentSaves - 1).clamp(0, 0x7fffffff);
    setState(() {
      _savedOverride = willBeSaved;
      _savesOverride = nextSaves;
    });
    final reelsProvider = context.read<ReelsProvider>();
    final savedListingsProvider = context.read<SavedListingsProvider>();
    reelsProvider.setSaveStatus(reelId, willBeSaved);
    if (!willBeSaved) {
      savedListingsProvider.removeReelLocally(reelId.toString());
    }
    try {
      final res = await ApiService.saveList(
        userId,
        reelId,
        isSave: willBeSaved,
      );
      if (!res.success) {
        if (!mounted) return;
        setState(() {
          _savedOverride = currentlySaved;
          _savesOverride = currentSaves;
        });
        reelsProvider.setSaveStatus(reelId, currentlySaved);
      } else {
        await savedListingsProvider.refresh(userId);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savedOverride = currentlySaved;
        _savesOverride = currentSaves;
      });
      reelsProvider.setSaveStatus(reelId, currentlySaved);
    }
  }

  Future<void> _onShare(
    int currentShares,
    String videoUrl,
    String title,
  ) async {
    if (_shareInProgress) return;
    final detail = context.read<ReelDetailProvider>().detail;
    final reelId = int.tryParse(detail?.id ?? widget.id) ?? 0;
    setState(() => _shareInProgress = true);
    final text = videoUrl.isNotEmpty ? '$title\n$videoUrl' : title;
    try {
      if (reelId != 0) {
        await ApiService.shareCount(reelId);
        setState(() => _sharesOverride = currentShares + 1);
      }
      await SharePlus.instance.share(ShareParams(text: text, subject: title));
    } finally {
      if (mounted) {
        setState(() => _shareInProgress = false);
      }
    }
  }
}

/// Same stack as home feed: [reelVideoController] → `flutter_video_caching` proxy + `video_player`.
class _DetailVideoPlayer extends StatefulWidget {
  const _DetailVideoPlayer({
    super.key,
    required this.videoUrl,
    this.thumbUrl = '',
    this.script,
    required this.id,
    this.sellerUserId,
    this.detailOwnerUserId,
    required this.seller,
    required this.title,
    required this.sellerMobile,
  });

  final String videoUrl;
  final String thumbUrl;

  /// TTS alignment JSON from reel detail (`script`).
  final String? script;
  final String id;
  final String? sellerUserId;

  /// Listing owner `user_id` from reel detail API (chat `receiver_id`).
  final String? detailOwnerUserId;
  final String seller;
  final String title;
  final String sellerMobile;

  @override
  State<_DetailVideoPlayer> createState() => _DetailVideoPlayerState();
}

class _DetailVideoPlayerState extends State<_DetailVideoPlayer> {
  static bool _fallbackSnackShown = false;
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _error = false;
  final ValueNotifier<bool> _isBuffering = ValueNotifier(false);
  final ValueNotifier<bool> _isPlaying = ValueNotifier(false);
  final ValueNotifier<bool> _pausedByUser = ValueNotifier(false);
  final ValueNotifier<double> _progressNotifier = ValueNotifier(0);
  /// Listing detail only — does not affect home feed or other screens.
  bool _isMuted = false;
  bool _isSeeking = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  void _onVideoUpdate() {
    if (!mounted) return;
    final ctrl = _controller;
    if (ctrl == null) return;
    // Notifiers — no setState needed for these.
    _isBuffering.value = ctrl.value.isBuffering;
    _isPlaying.value = ctrl.value.isPlaying;
    if (!_isSeeking) {
      final dur = ctrl.value.duration.inMilliseconds;
      final pos = ctrl.value.position.inMilliseconds;
      if (dur > 0) {
        _progressNotifier.value = (pos / dur).clamp(0.0, 1.0);
      }
    }
  }

  @override
  void didUpdateWidget(_DetailVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      final c = _controller;
      if (c != null) {
        if (_initialized) c.removeListener(_onVideoUpdate);
        c.dispose();
      }
      _controller = null;
      _initialized = false;
      _error = false;
      _pausedByUser.value = false;
      _isBuffering.value = false;
      _isPlaying.value = false;
      _progressNotifier.value = 0;
      _isSeeking = false;
      _isMuted = false;
      _initVideo();
    }
  }

  Widget _posterLayer() {
    if (widget.thumbUrl.isEmpty) {
      return const ColoredBox(color: Colors.black);
    }
    return CachedNetworkImage(
      imageUrl: widget.thumbUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (context, url) => ColoredBox(
        color: Colors.black,
        child: Center(
          child: SizedBox(
            width: 28.w,
            height: 28.w,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      ),
      errorWidget: (context, url, error) =>
          const ColoredBox(color: Colors.black),
    );
  }

  Future<void> _initVideo() async {
    if (widget.videoUrl.trim().isEmpty) {
      if (mounted) setState(() => _error = true);
      return;
    }
    prefetchReelVideoCache(widget.videoUrl);
    VideoPlayerController? c;
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          debugPrint(
            '[DetailVideo][id=${widget.key}] ${attempt == 0 ? "cache-proxy" : "direct"} attempt for ${widget.videoUrl}',
          );
          c = attempt == 0
              ? await reelVideoController(widget.videoUrl)
              : await reelVideoControllerDirect(widget.videoUrl);
          if (c == null) continue;
          await c.initialize().timeout(const Duration(seconds: 90));
          await waitForNonZeroVideoSize(c);
          debugPrint(
            '[DetailVideo] ${attempt == 0 ? "cache-proxy" : "direct"} success',
          );
          if (attempt == 1) {
            _showDirectFallbackSnackOnce();
          }
          break;
        } catch (_) {
          await c?.dispose();
          c = null;
        }
      }
      if (c == null) {
        if (mounted) setState(() => _error = true);
        return;
      }
      if (!mounted) {
        c.dispose();
        return;
      }
      _controller = c;
      c.addListener(_onVideoUpdate);
      await c.setVolume(_isMuted ? 0 : 1);
      setState(() => _initialized = true);
      _controller!.setLooping(true);
      _controller!.play();
    } catch (_) {
      await c?.dispose();
      if (mounted) setState(() => _error = true);
    }
  }

  void _showDirectFallbackSnackOnce() {
    if (_fallbackSnackShown || !mounted) return;
    _fallbackSnackShown = true;
    assert(() {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Playback fallback: using direct stream'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      return true;
    }());
  }

  @override
  void dispose() {
    _isBuffering.dispose();
    _isPlaying.dispose();
    _pausedByUser.dispose();
    _progressNotifier.dispose();
    final c = _controller;
    if (c != null) {
      if (_initialized) c.removeListener(_onVideoUpdate);
      c.dispose();
    }
    super.dispose();
  }

  void _togglePlay() {
    if (!_initialized || _controller == null) return;
    if (_isSeeking) return; // ignore taps while seek-dragging
    if (_controller!.value.isPlaying) {
      _pausedByUser.value = true;
      _controller!.pause();
    } else {
      _pausedByUser.value = false;
      _controller!.play();
    }
  }

  void _onSeekUpdate(double fraction) {
    if (!_initialized || _controller == null) return;
    _progressNotifier.value = fraction.clamp(0.0, 1.0);
  }

  Future<void> _onSeekEnd(double fraction) async {
    if (!_initialized || _controller == null) return;
    final dur = _controller!.value.duration;
    if (dur.inMilliseconds <= 0) return;
    final target = Duration(
      milliseconds: (fraction.clamp(0.0, 1.0) * dur.inMilliseconds).round(),
    );
    await _controller!.seekTo(target);
    if (mounted) {
      setState(() => _isSeeking = false);
      // Resume if it was playing before seek.
      if (!_pausedByUser.value) _controller!.play();
    }
  }

  Future<void> _toggleMute() async {
    if (!_initialized || _controller == null) return;
    final next = !_isMuted;
    setState(() => _isMuted = next);
    await _controller!.setVolume(next ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final videoSize = (_initialized && ctrl != null)
        ? videoLayoutSizeOrPortraitFallback(ctrl.value)
        : null;
    return Stack(
      clipBehavior: Clip.hardEdge,
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _togglePlay,
            child: Stack(
              fit: StackFit.expand,
              alignment: Alignment.center,
              children: [
                Positioned.fill(child: _posterLayer()),
                if (videoSize != null && ctrl != null)
                  Positioned.fill(
                    child: FittedBox(
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: videoSize.width,
                        height: videoSize.height,
                        child: ColorFiltered(
                          colorFilter: const ColorFilter.matrix(<double>[
                            1.12, 0, 0, 0, 8,
                            0, 1.12, 0, 0, 8,
                            0, 0, 1.12, 0, 8,
                            0, 0, 0, 1, 0,
                          ]),
                          child: VideoPlayer(ctrl),
                        ),
                      ),
                    ),
                  ),
                if (!_initialized && !_error)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.12),
                      child: Center(
                        child: SizedBox(
                          width: 36.w,
                          height: 36.w,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_error)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black54,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 48.sp,
                              color: Colors.white70,
                            ),
                            SizedBox(height: 8.h),
                            Text(
                              'Video load failed',
                              style: TextStyle(
                                fontSize: 14.sp,
                                color: Colors.white70,
                              ),
                            ),
                            SizedBox(height: 8.h),
                            TextButton.icon(
                              onPressed: () {
                                setState(() => _error = false);
                                _initVideo();
                              },
                              icon: Icon(
                                Icons.refresh_rounded,
                                size: 20.sp,
                                color: AppColors.primary,
                              ),
                              label: Text(
                                'Retry',
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        // Bottom-right action stack: Chat → Call → Mute.
        Positioned(
          right: 12.w,
          bottom: 12.h,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    final reelId = int.tryParse(widget.id) ?? 0;
                    final ownerFromDetail =
                        (widget.detailOwnerUserId ?? '').trim();
                    final ownerFallback =
                        (widget.sellerUserId ?? '').trim();
                    final receiverId = int.tryParse(
                          ownerFromDetail.isNotEmpty
                              ? ownerFromDetail
                              : ownerFallback,
                        ) ??
                        0;
                    if (reelId <= 0 || receiverId <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Chat not available'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                    if (_isOwnListing(context, receiverId)) {
                      _showOwnListingNotice(context);
                      return;
                    }
                    Get.to(
                      () => ChatDetailScreen(
                        reelId: reelId,
                        receiverId: receiverId,
                        receiverName: widget.seller,
                        reelTitle: widget.title,
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(22.r),
                  child: Ink(
                    width: 44.w,
                    height: 44.w,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 22.sp,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 10.h),
              Opacity(
                opacity: widget.sellerMobile.isEmpty ? 0.6 : 1,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () async {
                      if (widget.sellerMobile.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Seller contact not available'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        return;
                      }
                      final tel = widget.sellerMobile.length == 10
                          ? 'tel:+91${widget.sellerMobile}'
                          : widget.sellerMobile.startsWith('+')
                              ? 'tel:${widget.sellerMobile}'
                              : 'tel:+91${widget.sellerMobile}';
                      final uri = Uri.parse(tel);
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                    borderRadius: BorderRadius.circular(22.r),
                    child: Ink(
                      width: 44.w,
                      height: 44.w,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: context.themeFg.withValues(alpha: 0.15),
                            blurRadius: 12,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.phone_rounded,
                        size: 22.sp,
                        color: AppColors.primaryForeground,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: 10.h),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _initialized ? _toggleMute : null,
                  borderRadius: BorderRadius.circular(22.r),
                  child: Ink(
                    width: 44.w,
                    height: 44.w,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Icon(
                      _isMuted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      size: 22.sp,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Buffering spinner — only this widget rebuilds on buffer change.
        ValueListenableBuilder<bool>(
          valueListenable: _isBuffering,
          builder: (_, buffering, __) {
            if (!buffering || !_initialized) return const SizedBox.shrink();
            return Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.12),
                child: Center(
                  child: SizedBox(
                    width: 36.w,
                    height: 36.w,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        // Play icon — only rebuilds when _pausedByUser or _isBuffering changes.
        AnimatedBuilder(
          animation: Listenable.merge([_pausedByUser, _isBuffering]),
          builder: (_, __) {
            if (!_initialized || !_pausedByUser.value || _isBuffering.value) {
              return const SizedBox.shrink();
            }
            return Positioned.fill(
              child: IgnorePointer(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 64.w,
                      height: 64.w,
                      decoration: BoxDecoration(
                        color: AppColors.primaryForeground.withValues(alpha: 0.28),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 36.sp,
                        color: AppColors.primaryForeground,
                      ),
                    ),
                    SizedBox(height: 12.h),
                    Text(
                      'Tap to play',
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.9),
                        shadows: const [
                          Shadow(blurRadius: 8, color: Colors.black54),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        // Removed "Tap to pause" hint.
        const SizedBox.shrink(),
        // Seekable progress bar — always on top so touch is not swallowed by
        // the full-screen GestureDetector below.
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: _progressNotifier,
            builder: (context, progress, _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_initialized && _controller != null)
                    Padding(
                      padding: EdgeInsets.only(left: 16.w, bottom: 4.h),
                      child: Text(
                        () {
                          final dur = _controller!.value.duration;
                          final pos = Duration(
                            milliseconds:
                                (progress * dur.inMilliseconds).round(),
                          );
                          final fmt = (Duration d) {
                            final m = d.inMinutes
                                .remainder(60)
                                .toString()
                                .padLeft(1, '0');
                            final s = d.inSeconds
                                .remainder(60)
                                .toString()
                                .padLeft(2, '0');
                            return '$m:$s';
                          };
                          return fmt(pos);
                        }(),
                        style: TextStyle(
                          fontSize: 10.sp,
                          color: Colors.white60,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final barWidth = constraints.maxWidth;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart:
                            (_initialized && _controller != null)
                                ? (_) {
                                    setState(() => _isSeeking = true);
                                    if (!_pausedByUser.value) {
                                      _controller!.pause();
                                    }
                                  }
                                : null,
                        onHorizontalDragUpdate:
                            (_initialized && _controller != null)
                                ? (details) {
                                    final fraction =
                                        (details.localPosition.dx / barWidth)
                                            .clamp(0.0, 1.0);
                                    _onSeekUpdate(fraction);
                                  }
                                : null,
                        onHorizontalDragEnd:
                            (_initialized && _controller != null)
                                ? (_) => _onSeekEnd(_progressNotifier.value)
                                : null,
                        onTapDown: (_initialized && _controller != null)
                            ? (details) {
                                final fraction =
                                    (details.localPosition.dx / barWidth)
                                        .clamp(0.0, 1.0);
                                setState(() => _isSeeking = true);
                                if (!_pausedByUser.value) {
                                  _controller!.pause();
                                }
                                _onSeekUpdate(fraction);
                                _onSeekEnd(fraction);
                              }
                            : null,
                        child: SizedBox(
                          height: 28.h,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: SizedBox(
                              height: 3,
                              child: LinearProgressIndicator(
                                value: progress,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation(
                                  AppColors.primary,
                                ),
                                minHeight: 3,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({required this.icon, this.onTap, Color? color})
    : color = color ?? AppColors.primaryForeground;

  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12.r),
        child: Container(
          width: 40.w,
          height: 40.w,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12.r),
          ),
          child: Icon(icon, size: 20.sp, color: color),
        ),
      ),
    );
  }
}
