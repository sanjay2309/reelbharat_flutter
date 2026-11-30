import 'dart:io';
import 'dart:async';
import 'package:http/http.dart' as http;

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, ValueListenable;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../core/api/api_constants.dart';
import '../core/api/sarvam_constants.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/theme_ext.dart';
import '../core/widgets/back_button_app.dart';
import '../core/widgets/gradient_button.dart';
import '../core/widgets/mobile_layout.dart';
import '../models/category_field_model.dart';
import '../models/hook_video_model.dart';
import '../models/reel_model.dart';
import '../models/category_model.dart';
import '../models/language_model.dart';
import '../models/state_model.dart';
import '../models/plans_model.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/my_listings_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/reel_upload_overlay_provider.dart';
import '../providers/subscriptions_provider.dart';
import '../services/api_service.dart';
import '../services/sarvam_tts_service.dart';
import '../services/gemini_service.dart';
import '../services/video_audio_merge_service.dart';
import '../utils/create_reel_log.dart';
import '../utils/reel_video_watermark_export.dart';
import '../utils/google_places_geo_utils.dart';
import '../widgets/area_places_autocomplete_field.dart';
import 'dashboard_screen.dart';
import 'language_select_screen.dart';
import 'subscription_screen.dart';
import '../utils/categories_with_all.dart';
import '../providers/reels_provider.dart';

class CreateReelScreen extends StatefulWidget {
  const CreateReelScreen({
    super.key,
    this.embedInDashboard = false,
    this.onSwitchTab,
    this.repostSource,
    this.editExisting = false,
  });

  final bool embedInDashboard;
  final ValueChanged<int>? onSwitchTab;

  /// When set, prefills from this listing. Recreate uses [ReelModel.creationMethod]
  /// (`ai` vs manual) to open the matching flow on the dynamic details step.
  final ReelModel? repostSource;

  /// When true with [repostSource], updates the listing via [ApiService.editReel] (no full video re-download).
  final bool editExisting;

  @override
  State<CreateReelScreen> createState() => _CreateReelScreenState();
}

/// Fixed target length for Create Reel With Us script.
const int _kAiReelDurationSec = 30;

String _fieldNorm(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

bool _fieldLabelHasAny(CategoryFieldModel f, List<String> aliases) =>
    _labelTextHasAny(f.fieldLabel, aliases);

bool _labelTextHasAny(String rawLabel, List<String> aliases) {
  final label = _fieldNorm(rawLabel);
  final compact = label.replaceAll(RegExp(r'[\s:_\-]+'), '');
  for (final alias in aliases) {
    final a = _fieldNorm(alias);
    if (a.isEmpty) continue;
    final ac = a.replaceAll(RegExp(r'[\s:_\-]+'), '');
    final asciiAlias = RegExp(r'^[a-z0-9 ]+$').hasMatch(a);
    if (asciiAlias) {
      final tokenMatch = RegExp(
        '(^|[^a-z0-9])${RegExp.escape(a)}([^a-z0-9]|\$)',
      ).hasMatch(label);
      if (label == a || tokenMatch || compact == ac) return true;
    } else if (label == a || label.contains(a) || compact.contains(ac)) {
      return true;
    }
  }
  return false;
}

bool _isStateCategoryField(CategoryFieldModel f) =>
    _isStateFieldIdOrLabel(f.fieldId, f.fieldLabel);

/// Same test as [_isStateCategoryField] for a saved reel field (id + label).
bool _isStateFieldIdOrLabel(String fieldId, String label) {
  final id = fieldId.trim();
  if (id == '118' || id == '116') return false;
  if (id == '117') return true;
  return _labelTextHasAny(label, const [
    'state',
    'rajya',
    'સ્ટેટ',
    'રાજ્ય',
    'રાજય',
    'राज्य',
    'स्टेट',
    'प्रदेश',
  ]);
}

bool _isFullAddressCategoryField(CategoryFieldModel f) {
  final l = _fieldNorm(f.fieldLabel);
  final compact = l.replaceAll(RegExp(r'[\s:_\-]+'), '');
  return (l.contains('full') || compact.contains('full')) &&
      (l.contains('address') ||
          l.contains('addr') ||
          l.contains('એડ્રેસ') ||
          l.contains('एड्रेस') ||
          l.contains('સરનામ'));
}

/// Area/location slot for dedupe — excludes full-address rows.
bool _isAreaSlotCategoryField(CategoryFieldModel f) {
  if (_isFullAddressCategoryField(f)) return false;
  return _isAreaCategoryField(f);
}

/// Native "Rajya" row from API — user wants State only, not a separate Rajya field.
bool _isNativeRajyaStateField(CategoryFieldModel f) {
  if (!_isStateCategoryField(f)) return false;
  final l = _fieldNorm(f.fieldLabel);
  if (l.contains('स्टेट') || l.contains('સ્ટેટ')) return false;
  if (l == 'state' ||
      l.startsWith('state ') ||
      l.endsWith(' state') ||
      l.contains(' state ')) {
    return false;
  }
  return l.contains('राज्य') ||
      l.contains('રાજ્ય') ||
      l.contains('rajya') ||
      l.contains('प्रदेश');
}

int _stateFieldPriority(CategoryFieldModel f) {
  if (_isNativeRajyaStateField(f)) return 5;
  if (f.fieldId.trim() == '117') return 100;
  final l = _fieldNorm(f.fieldLabel);
  if (l.contains('स्टेट') || l.contains('સ્ટેટ')) return 95;
  if (l == 'state' ||
      l.startsWith('state ') ||
      l.endsWith(' state') ||
      l.contains(' state ')) {
    return 90;
  }
  return 50;
}

String _stateFieldDisplayLabel(String formLanguage) {
  final lang = formLanguage.trim().toLowerCase();
  if (lang.contains('gujarati')) return 'સ્ટેટ';
  if (lang.contains('marathi')) return 'राज्य';
  if (lang.contains('hindi')) return 'स्टेट';
  return 'State';
}

int _areaFieldPriority(CategoryFieldModel f) {
  if (f.fieldId.trim() == '116') return 100;
  final l = _fieldNorm(f.fieldLabel);
  if (l.contains('एरिया') ||
      l.contains('એરિયા') ||
      l.contains('વિસ્તાર') ||
      l.contains('क्षेत्र')) {
    return 90;
  }
  return 50;
}

/// Backend often sends both Rajya and State rows — keep State (state list dropdown) only.
List<CategoryFieldModel> _dedupeLocationCategoryFields(
  List<CategoryFieldModel> fields,
) {
  CategoryFieldModel? bestState;
  CategoryFieldModel? bestArea;
  final hasNonRajyaState = fields.any(
    (f) => _isStateCategoryField(f) && !_isNativeRajyaStateField(f),
  );

  for (final f in fields) {
    if (_isCityCategoryField(f)) continue;
    if (_isStateCategoryField(f)) {
      if (hasNonRajyaState && _isNativeRajyaStateField(f)) continue;
      if (bestState == null ||
          _stateFieldPriority(f) > _stateFieldPriority(bestState)) {
        bestState = f;
      }
    } else if (_isAreaSlotCategoryField(f)) {
      if (bestArea == null || _areaFieldPriority(f) > _areaFieldPriority(bestArea)) {
        bestArea = f;
      }
    }
  }

  final keepStateId = bestState?.fieldId.trim();
  final keepAreaId = bestArea?.fieldId.trim();

  return fields.where((f) {
    if (_isCityCategoryField(f)) return false;
    if (_isStateCategoryField(f)) {
      return keepStateId != null && f.fieldId.trim() == keepStateId;
    }
    if (_isAreaSlotCategoryField(f)) {
      return keepAreaId != null && f.fieldId.trim() == keepAreaId;
    }
    return true;
  }).toList(growable: false);
}

String _createReelUiMessage(String language, String key) {
  final lang = language.trim().toLowerCase();
  if (lang.contains('gujarati')) {
    return switch (key) {
      'select_state_first' => 'પહેલા સ્ટેટ પસંદ કરો',
      'select_state_city_first' => 'પહેલા સ્ટેટ અને શહેર પસંદ કરો',
      'area_outside_city' =>
          'આ વિસ્તાર પસંદ કરેલા શહેર/સ્ટેટ માં નથી. ફક્ત સ્થાનિક સૂચનાઓ પસંદ કરો.',
      _ => key,
    };
  }
  if (lang.contains('marathi')) {
    return switch (key) {
      'select_state_first' => 'आधी राज्य निवडा',
      'select_state_city_first' => 'आधी राज्य आणि शहर निवडा',
      'area_outside_city' =>
          'हा परिसर निवडलेल्या शहर/राज्यात नाही. फक्त स्थानिक सूचना निवडा.',
      _ => key,
    };
  }
  if (lang.contains('hindi')) {
    return switch (key) {
      'select_state_first' => 'पहले स्टेट चुनें',
      'select_state_city_first' => 'पहले स्टेट और शहर चुनें',
      'area_outside_city' =>
          'यह क्षेत्र चुने शहर/राज्य में नहीं है। केवल स्थानीय सुझाव चुनें।',
      _ => key,
    };
  }
  return switch (key) {
    'select_state_first' => 'Select State first',
    'select_state_city_first' => 'Select State and City first',
    'area_outside_city' =>
        'This area is outside the selected city/state. Pick a local suggestion only.',
    _ => key,
  };
}

bool _isCityCategoryField(CategoryFieldModel f) {
  final id = f.fieldId.trim();
  if (id == '117' || id == '116') return false;
  if (id == '118') return true;
  return _fieldLabelHasAny(f, const [
    'city',
    'shehar',
    'shahar',
    'સિટી',
    'શહેર',
    'सिटी',
    'शहर',
    'नगर',
  ]);
}

bool _isAreaCategoryField(CategoryFieldModel f) {
  if (_isFullAddressCategoryField(f)) return false;
  final id = f.fieldId.trim();
  if (id == '117' || id == '118') return false;
  if (id == '116') return true;
  return _fieldLabelHasAny(f, const [
    'area',
    'location',
    'address',
    'vistar',
    'sthan',
    'એરિયા',
    'વિસ્તાર',
    'સ્થાન',
    'સરનામું',
    'સરનામુ',
    'विस्तार',
    'एरिया',
    'क्षेत्र',
    'इलाका',
    'स्थान',
    'पता',
  ]);
}

/// Maps GET-languages row to script labels (Hindi | English | Gujarati).
String _languageIdFromReel(ReelModel reel, List<LanguageModel> langs) {
  final lid = reel.languageId;
  if (lid != null && lid > 0) return lid.toString();
  return langs.isNotEmpty ? langs.first.id : '1';
}

String _aiLanguageLabelForId(String langId, List<LanguageModel> langs) {
  final id = langId.trim();
  for (final l in langs) {
    if (l.id.trim() == id) {
      return _normalizeAiReelLanguageFromPicker(l.languageName, l.languageCode);
    }
  }
  return 'Gujarati';
}

String _normalizeAiReelLanguageFromPicker(
  String languageName,
  String languageCode,
) {
  final n = languageName.trim().toLowerCase();
  final c = languageCode.trim().toLowerCase();
  if (n.contains('english') || c == 'en') return 'English';
  if (n.contains('hindi') || c == 'hi') return 'Hindi';
  // Was falling through to Gujarati: Marathi reels got a Gujarati script,
  // voice and form text.
  if (n.contains('marathi') || n.contains('मराठी') || c == 'mr') {
    return 'Marathi';
  }
  if (n.contains('gujarati') || c == 'gu') return 'Gujarati';
  return 'Gujarati';
}

class _CreateReelScreenState extends State<CreateReelScreen> {
  String? _method; // 'manual' | 'ai'
  int _step = 0;
  String _category = '';
  String _categoryLanguageId = '';
  XFile? _selectedVideoFile;
  int _aiTotalDurationSec = 60;
  bool _aiScriptGenTriggered = false;
  static const int _kAiUploadSlotCount = 6;
  final List<XFile?> _aiGridVideos =
      List<XFile?>.filled(_kAiUploadSlotCount, null);
  final List<int> _aiGridSecs = List<int>.filled(_kAiUploadSlotCount, 0);
  // Hook video selected from server (replaces static asset path).
  String? _selectedHookVideoId;   // server id
  String? _selectedHookVideoUrl;  // network URL used for playback + merge
  bool _aiSegmentMergeBusy = false;

  int get _aiGridUsedSecondsTotal =>
      _aiGridSecs.fold<int>(0, (a, b) => a + b);
  bool _publishing = false;

  // Create Reel With Us (AI flow)
  /// Hindi | English | Gujarati — script language + TTS voice.
  String _aiReelLanguage = 'Gujarati';
  String _aiVoiceGender = 'male';
  String _aiVoiceSpeaker = SarvamConstants.maleVoices[0];
  final _scriptAfterAiController = TextEditingController();
  bool _aiScriptLoading = false;

  /// Category field_label → value snapshot after successful script step (for publish API).
  Map<String, String> _aiSavedCategoryFieldValues = {};
  String? _aiAudioPath;
  double _aiHookScriptOffsetSec = 0;
  bool _ttsLoading = false;

  /// Local path to merged MP4 after FFmpeg (AI flow).
  String? _aiMergedVideoPath;
  bool _aiMergeLoading = false;
  bool _aiMergeFailed = false;
  final ValueNotifier<_AiProgressState?> _aiProgress =
      ValueNotifier<_AiProgressState?>(null);
  Timer? _aiProgressTimer;

  /// Repost: loading category fields + downloading source video.
  bool _repostBootstrapping = false;
  bool _repostBootstrapScheduled = false;

  /// Edit: preview current video from URL; no local file until user re-uploads.
  String? _editPreviewVideoUrl;

  bool _subscriptionChecking = false;
  bool _subscriptionAllowed = true;
  bool _subscriptionRedirected = false;

  /// From `/get-category-fields` after category Next (AI flow).
  List<CategoryFieldModel> _aiCategoryFields = [];
  bool _aiCategoryNavLoading = false;
  final ValueNotifier<String?> _selectedCategoryFieldsGroup =
      ValueNotifier<String?>(null);
  final Map<String, TextEditingController> _aiCustomFieldControllers = {};
  final Map<String, String?> _aiDropdownSelections = {};
  final Map<String, String?> _aiRadioSelections = {};

  /// field_id → selected option labels (multi-select).
  final Map<String, Set<String>> _aiCheckboxSelections = {};

  int get _aiStepDetails => 2;
  int get _aiStepUpload => 3;
  int get _aiStepScript => 4;
  int get _aiStepVoicePreview => 5;
  int get _aiStepPublish => 6;

  @override
  void initState() {
    super.initState();
    if (widget.repostSource != null) {
      _repostBootstrapping = true;
      if (!widget.editExisting) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _checkSubscription());
      }
    }
  }

  @override
  void dispose() {
    _aiProgressTimer?.cancel();
    _aiProgress.dispose();
    _selectedCategoryFieldsGroup.dispose();
    for (final c in _aiCustomFieldControllers.values) {
      c.dispose();
    }
    _aiCustomFieldControllers.clear();
    _scriptAfterAiController.dispose();
    super.dispose();
  }

  bool _isSubscriptionActive(MySubscription? s) {
    if (s == null) return false;
    final st = s.status.trim().toLowerCase();
    if (st.isNotEmpty && st != 'active') return false;
    if (s.reelsTotal > 0 && s.reelsUsed >= s.reelsTotal) return false;
    final endRaw = s.endDate.trim();
    if (endRaw.isNotEmpty) {
      try {
        final end = DateTime.parse(endRaw).toLocal();
        if (DateTime.now().isAfter(end)) return false;
      } catch (_) {
        // Best-effort only.
      }
    }
    return true;
  }

  Future<bool> _checkSubscription() async {
    // Editing an existing listing should not be blocked.
    if (widget.editExisting) return true;
    if (_subscriptionChecking) return false;
    if (!mounted) return false;

    setState(() {
      _subscriptionChecking = true;
      _subscriptionAllowed = true;
    });
    try {
      final sp = context.read<SubscriptionsProvider>();
      await sp.loadMySubscription();
      if (!mounted) return false;
      final ok = _isSubscriptionActive(sp.current);
      setState(() => _subscriptionAllowed = ok);
      if (!ok && !_subscriptionRedirected) {
        _subscriptionRedirected = true;
        // Reason travels with the route: a snackbar here would land on top of
        // the Subscribe button on the plans screen.
        Get.off(
          () => const SubscriptionScreen(
            notice: 'Please subscribe to create reels',
          ),
        );
      }
      return ok;
    } catch (_) {
      // If check fails, allow user to proceed (best-effort).
      if (mounted) setState(() => _subscriptionAllowed = true);
      return true;
    } finally {
      if (mounted) setState(() => _subscriptionChecking = false);
    }
  }

  void _clearAiProgress() {
    _aiProgressTimer?.cancel();
    _aiProgressTimer = null;
    _aiProgress.value = null;
  }

  void _completeAiProgress() {
    _aiProgressTimer?.cancel();
    _aiProgressTimer = null;
    final current = _aiProgress.value;
    if (current == null) return;
    if (current.progress >= 100) return;
    _aiProgress.value = _AiProgressState(
      stageKey: current.stageKey,
      stageTitle: current.stageTitle,
      helperText: current.helperText,
      progress: 100,
    );
  }

  void _setAiProgress(_AiProgressState next) {
    _aiProgress.value = next;
  }

  void _startAiProgress({required List<_AiProgressStage> stages}) {
    _aiProgressTimer?.cancel();
    if (stages.isEmpty) {
      _aiProgress.value = null;
      return;
    }
    var stageIndex = 0;
    var progress = 1;
    void scheduleTick() {
      final current = stages[stageIndex];
      _aiProgressTimer = Timer(current.tickEvery, () {
        progress += 1;
        final isLastStage = stageIndex == stages.length - 1;
        if (isLastStage && progress > 99) {
          progress = 99;
        } else if (progress > 100) {
          if (stageIndex < stages.length - 1) {
            stageIndex += 1;
            progress = 1;
          } else {
            progress = 100;
          }
        }
        final next = stages[stageIndex];
        _setAiProgress(
          _AiProgressState(
            stageKey: next.key,
            stageTitle: next.title,
            helperText: next.helperText,
            progress: progress,
          ),
        );
        final shouldContinue = stageIndex < stages.length - 1 || progress < 99;
        if (shouldContinue) {
          scheduleTick();
        }
      });
    }

    _setAiProgress(
      _AiProgressState(
        stageKey: stages[stageIndex].key,
        stageTitle: stages[stageIndex].title,
        helperText: stages[stageIndex].helperText,
        progress: progress,
      ),
    );
    scheduleTick();
  }

  String _categoryIdForName(String categoryName) {
    for (final c in context.read<CategoriesProvider>().categories) {
      if (c.categoryName == categoryName) return c.id;
    }
    return '';
  }

  Future<void> _ensureCategoriesLoaded(CategoriesProvider cp) async {
    if (cp.loaded) return;
    if (!cp.loading) {
      await cp.loadCategories();
      return;
    }
    for (var i = 0; i < 400 && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      if (cp.loaded || !cp.loading) break;
    }
  }

  void _clearAiCategoryFieldsState() {
    for (final c in _aiCustomFieldControllers.values) {
      c.dispose();
    }
    _aiCustomFieldControllers.clear();
    _aiDropdownSelections.clear();
    _aiRadioSelections.clear();
    _aiCheckboxSelections.clear();
    _aiCategoryFields = [];
    _aiSavedCategoryFieldValues.clear();
    _categoryLanguageId = '';
    _aiReelLanguage = 'Gujarati';
  }

  Future<void> _continueAfterAiUpload() async {
    if (_aiSegmentMergeBusy) return;

    final ordered = <XFile>[];
    for (var i = 0; i < _kAiUploadSlotCount; i++) {
      final v = _aiGridVideos[i];
      if (v != null) ordered.add(v);
    }
    if (ordered.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please upload at least one video clip'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final totalSecs = _aiGridUsedSecondsTotal;
    final minRequired = switch (_aiTotalDurationSec) {
      45 => 35,
      60 => 50,
      90 => 80,
      _ => 0,
    };
    if (minRequired > 0 && totalSecs < minRequired) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'For a ${_aiTotalDurationSec}s reel, upload at least ${minRequired}s of video (you have ${totalSecs}s).',
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }

    var completed = false;
    setState(() => _aiSegmentMergeBusy = true);
    _startAiProgress(
      stages: const [
        _AiProgressStage(
          key: _AiProgressKeys.prepareVideo,
          title: 'Preparing Video',
          helperText: 'Combining selected video clips...',
          tickEvery: Duration(seconds: 1),
        ),
      ],
    );
    try {
      final paths = ordered.map((e) => e.path).toList();
      final mergedPath =
          await VideoAudioMergeService.normalizeAndConcatToVertical1080x1920(
            paths,
          );
      if (!mounted) return;
      setState(() {
        _selectedVideoFile = XFile(mergedPath, name: 'segments_merged.mp4');
        _aiMergedVideoPath = null;
        _aiHookScriptOffsetSec = 0;
        _aiMergeFailed = false;
        _aiScriptGenTriggered = false;
        _step = _aiStepScript;
      });
      completed = true;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not prepare videos: $e'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (completed) _completeAiProgress();
      _clearAiProgress();
      if (mounted) setState(() => _aiSegmentMergeBusy = false);
    }
  }

  Future<void> _setAiGridVideo(int slotIndex, XFile? file) async {
    if (file == null) return;
    if (slotIndex < 0 || slotIndex >= _kAiUploadSlotCount) return;

    final d = await _probeVideoDuration(file.path);
    if (!mounted) return;
    if (d == null || d.inSeconds <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not read video duration. Please try another clip.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final sec = d.inSeconds;
    setState(() {
      _selectedVideoFile = null;
      _aiMergedVideoPath = null;
      _aiHookScriptOffsetSec = 0;
      _aiMergeFailed = false;
      _aiGridVideos[slotIndex] = file;
      _aiGridSecs[slotIndex] = sec;
    });
  }

  void _clearAiGridSlot(int slotIndex) {
    if (slotIndex < 0 || slotIndex >= _kAiUploadSlotCount) return;
    setState(() {
      _aiGridVideos[slotIndex] = null;
      _aiGridSecs[slotIndex] = 0;
      _selectedVideoFile = null;
      _aiMergedVideoPath = null;
      _aiHookScriptOffsetSec = 0;
      _aiMergeFailed = false;
    });
  }

  /// Downloads a hook video from [url] to a temp file for FFmpeg processing.
  Future<String> _downloadHookVideoToTemp(String url) async {
    final uri = Uri.parse(url);
    final dir = await getTemporaryDirectory();
    final filename = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : 'hook.mp4';
    final outPath = '${dir.path}/hook_${DateTime.now().millisecondsSinceEpoch}_$filename';
    final out = File(outPath);

    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', uri))
          .timeout(const Duration(minutes: 5));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Hook video download failed: HTTP ${res.statusCode}');
      }
      final sink = out.openWrite();
      try {
        await res.stream.pipe(sink);
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
    return out.absolute.path;
  }

  Future<void> _openHookVideoPicker() async {
    // The picker loads page 1 itself and pages in more as the user scrolls.
    final selected = await Navigator.of(context).push<HookVideoModel>(
      MaterialPageRoute<HookVideoModel>(
        builder: (_) => _HookVideoPickerScreen(
          initiallySelectedId: _selectedHookVideoId,
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _selectedHookVideoId = selected.id;
      _selectedHookVideoUrl = selected.videoUrl;
    });
  }

  void _rebuildAiFieldWidgets(List<CategoryFieldModel> fields) {
    for (final c in _aiCustomFieldControllers.values) {
      c.dispose();
    }
    _aiCustomFieldControllers.clear();
    _aiDropdownSelections.clear();
    _aiRadioSelections.clear();
    _aiCheckboxSelections.clear();

    for (final f in fields) {
      // Treat State/City as dropdowns backed by APIs (even if backend sends Textbox).
      if (_isStateCategoryField(f) ||
          _isCityCategoryField(f) ||
          (f.useDropdown && !_isAreaCategoryField(f))) {
        _aiDropdownSelections[f.fieldId] = null;
      } else if (f.useRadio) {
        _aiRadioSelections[f.fieldId] = null;
      } else if (f.useCheckbox) {
        _aiCheckboxSelections[f.fieldId] = <String>{};
      } else {
        _aiCustomFieldControllers[f.fieldId] = TextEditingController();
      }
    }
  }

  String _locationFallbackLabel(String kind) {
    final lang = _aiReelLanguage.trim().toLowerCase();
    if (lang.contains('gujarati')) {
      return switch (kind) {
        'state' => 'સ્ટેટ',
        'city' => 'શહેર',
        'area' => 'વિસ્તાર',
        _ => kind,
      };
    }
    if (lang.contains('marathi')) {
      return switch (kind) {
        'state' => 'राज्य',
        'city' => 'शहर',
        'area' => 'परिसर',
        _ => kind,
      };
    }
    if (lang.contains('hindi')) {
      return switch (kind) {
        'state' => 'स्टेट',
        'city' => 'शहर',
        'area' => 'क्षेत्र',
        _ => kind,
      };
    }
    return switch (kind) {
      'state' => 'State',
      'city' => 'City',
      'area' => 'Area',
      _ => kind,
    };
  }

  List<CategoryFieldModel> _withLocationFallbackFields(
    List<CategoryFieldModel> fields,
  ) {
    final out = List<CategoryFieldModel>.from(fields);
    String groupName() {
      for (final f in fields) {
        final g = f.groupName.trim();
        if (g.isNotEmpty && !_fieldNorm(g).contains('reel type')) return g;
      }
      return 'Basic';
    }

    void addIfMissing({
      required bool Function(CategoryFieldModel f) exists,
      required String fieldId,
      required String label,
      required int ordering,
    }) {
      if (out.any(exists)) return;
      out.add(
        CategoryFieldModel(
          fieldId: fieldId,
          fieldType: 'Textbox',
          fieldLabel: label,
          fieldValues: const [],
          groupName: groupName(),
          isRequired: true,
          ordering: ordering,
        ),
      );
    }

    addIfMissing(
      exists: _isStateCategoryField,
      fieldId: '117',
      label: _locationFallbackLabel('state'),
      ordering: 13,
    );
    addIfMissing(
      exists: _isAreaCategoryField,
      fieldId: '116',
      label: _locationFallbackLabel('area'),
      ordering: 15,
    );

    final deduped = _dedupeLocationCategoryFields(out);
    deduped.sort((a, b) {
      final ag = a.groupName.trim().toLowerCase();
      final bg = b.groupName.trim().toLowerCase();
      final byGroup = ag.compareTo(bg);
      if (byGroup != 0) return byGroup;
      final ao = a.ordering;
      final bo = b.ordering;
      if (ao == 0 && bo == 0) return 0;
      if (ao == 0) return 1;
      if (bo == 0) return -1;
      return ao.compareTo(bo);
    });
    return deduped;
  }

  /// Maps API field labels → create-reel-manual payload (title/description/price/location).
  ({String title, String description, String price, String location})
  _listingPayloadFromCategoryMap(Map<String, String> m) {
    bool labelMatches(String label, List<String> keys) {
      final n = _fieldNorm(label);
      final compact = n.replaceAll(RegExp(r'[\s:_\-]+'), '');
      for (final key in keys) {
        final k = _fieldNorm(key);
        final kc = k.replaceAll(RegExp(r'[\s:_\-]+'), '');
        if (n == k || n.contains(k) || compact.contains(kc)) return true;
      }
      return false;
    }

    String pick(List<String> keys, [String fallback = '']) {
        for (final e in m.entries) {
        if (labelMatches(e.key, keys)) {
            final v = e.value.trim();
            if (v.isNotEmpty) return v;
        }
      }
      return fallback;
    }

    String pickByField(bool Function(CategoryFieldModel f) test) {
      for (final f in _aiCategoryFields.where(test)) {
        final label = f.fieldLabel.trim();
        if (label.isEmpty) continue;
        final v = (m[label] ?? '').trim();
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    var title = pick(const [
      'Title',
      'Listing title',
      'Name',
      'Business name',
      'શીર્ષક',
      'નામ',
      'शीर्षक',
      'नाम',
      'नाव', // Marathi
    ]);
    var description = pick(const [
      'Description',
      'Details',
      'About',
      'વર્ણન',
      'વિગત',
      'विवरण',
      'जानकारी',
      'वर्णन', // Marathi
      'माहिती',
      'तपशील',
    ]);
    var price = pick(const [
      'Price',
      'Amount',
      'Cost',
      'કિંમત',
      'ભાવ',
      'कीमत',
      'मूल्य',
      'किंमत', // Marathi
    ]);
    var location = pick(const [
      'Location',
      'Address',
      'Area',
      'City',
      'લોકેશન',
      'સરનામું',
      'વિસ્તાર',
      'શહેર',
      'लोकेशन',
      'पता',
      'क्षेत्र',
      'शहर',
      'पत्ता', // Marathi
      'परिसर',
    ]);
    if (location.isEmpty) {
      location = pickByField(_isAreaCategoryField);
    }
    if (location.isEmpty) {
      location = pickByField(_isCityCategoryField);
    }

    if (description.isEmpty && m.isNotEmpty) {
      description = m.entries.map((e) => '${e.key}: ${e.value}').join('\n');
    }
    if (title.isEmpty && m.isNotEmpty) {
      title = m.values.first.trim();
    }
    if (title.isEmpty) title = 'Listing';

    return (
      title: title,
      description: description,
      price: price,
      location: location,
    );
  }

  bool _isReelTypeGroupName(String group) {
    final n = group.trim().toLowerCase();
    return n.contains('reel type') || n.contains('reel_type');
  }

  List<CategoryFieldModel> _categoryFieldsForSubmit() {
    return List<CategoryFieldModel>.from(_aiCategoryFields);
  }

  String? _valueForCategoryField(CategoryFieldModel f) {
    final isStateOrCity =
        _isStateCategoryField(f) || _isCityCategoryField(f);
    if (isStateOrCity || (f.useDropdown && !_isAreaCategoryField(f))) {
      final v = _aiDropdownSelections[f.fieldId]?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }
    if (f.useRadio) {
      final v = _aiRadioSelections[f.fieldId]?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }
    if (f.useCheckbox) {
      final selected = _aiCheckboxSelections[f.fieldId];
      if (selected == null || selected.isEmpty) return null;
      return selected
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .join(', ');
    }
    final v = _aiCustomFieldControllers[f.fieldId]?.text.trim() ?? '';
    return v.isEmpty ? null : v;
  }

  Map<String, String> _labelToValueFromFieldIds(Map<String, String> fieldIdToValue) {
    final out = <String, String>{};
    for (final f in _aiCategoryFields) {
      final v = fieldIdToValue[f.fieldId]?.trim();
      if (v == null || v.isEmpty) continue;
      final label = f.fieldLabel.trim();
      out[label.isNotEmpty ? label : 'Field ${f.fieldId}'] = v;
    }
    return out;
  }

  /// The listing name as typed in its form field, or '' when there is none.
  /// Sent as reel_title so the reel is stored with its name.
  String _titleForSubmit(Map<String, String> fieldIdToValue) {
    const keys = [
      'business name / title',
      'business name',
      'title',
      'शीर्षक',
      'શીર્ષક',
      'नाव',
      'नाम',
      'નામ',
      'name',
    ];
    for (final k in keys) {
      for (final f in _aiCategoryFields) {
        if (!_labelTextHasAny(f.fieldLabel, [k])) continue;
        final v =
            (fieldIdToValue[f.fieldId] ?? _valueForCategoryField(f) ?? '').trim();
        if (v.isNotEmpty) return v;
      }
    }
    return '';
  }

  List<Map<String, dynamic>> _buildFieldJson(Map<String, String> fieldIdToValue) {
    final out = <Map<String, dynamic>>[];
    for (final f in _aiCategoryFields) {
      final fid = int.tryParse(f.fieldId) ?? 0;
      if (fid <= 0) continue;
      final v =
          fieldIdToValue[f.fieldId]?.trim() ?? _valueForCategoryField(f)?.trim();
      if (v == null || v.isEmpty) continue;
      out.add({'field_id': fid, 'field_value': v});
    }
    return out;
  }

  Future<void> _loadAiCategoryFieldsAndGoToDetails() async {
    if (_category.isEmpty || _aiCategoryNavLoading) return;
    final categoryId = _categoryIdForName(_category);
    if (categoryId.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not resolve category. Try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _aiCategoryNavLoading = true);
    try {
      var langId = _categoryLanguageId.trim();
      if (langId.isEmpty) {
        final picked = await showLanguagePickerSheet(context);
        if (!mounted) return;
        if (picked == null) {
          setState(() => _aiCategoryNavLoading = false);
          return;
        }
        langId = picked.id;
        _categoryLanguageId = langId;
        _aiReelLanguage = _normalizeAiReelLanguageFromPicker(
          picked.languageName,
          picked.languageCode,
        );
      }

      final rawFields = await ApiService.getCategoryFields(
        categoryId,
        languageId: langId,
      );
      if (!mounted) return;
      final fields = _withLocationFallbackFields(rawFields);
      _rebuildAiFieldWidgets(fields);
      setState(() {
        _aiCategoryFields = fields;
        // Default group selection: first group (or null). It will be refined to
        // the first incomplete group in the next step.
        _aiCategoryNavLoading = false;
        _step = 2;
      });
      _syncSelectedGroupToFirstIncompleteIfAny();
    } catch (e) {
      if (!mounted) return;
      setState(() => _aiCategoryNavLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Category fields: $e'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  List<String> _categoryFieldGroupsInOrder() {
    final out = <String>[];
    for (final f in _aiCategoryFields) {
      final g = f.groupName.trim();
      if (g.isEmpty) continue;
      if (!out.any((e) => e.toLowerCase() == g.toLowerCase())) out.add(g);
    }
    return out;
  }

  bool _isCategoryFieldFilled(CategoryFieldModel f) {
    final isStateOrCity =
        _isStateCategoryField(f) || _isCityCategoryField(f);
    if (isStateOrCity || (f.useDropdown && !_isAreaCategoryField(f))) {
      final v = _aiDropdownSelections[f.fieldId]?.trim();
      return v != null && v.isNotEmpty;
    }
    if (f.useRadio) {
      final v = _aiRadioSelections[f.fieldId]?.trim();
      return v != null && v.isNotEmpty;
    }
    if (f.useCheckbox) {
      final s = _aiCheckboxSelections[f.fieldId];
      return s != null && s.isNotEmpty;
    }
    final t = _aiCustomFieldControllers[f.fieldId]?.text.trim() ?? '';
    return t.isNotEmpty;
  }

  String? _firstIncompleteGroupName() {
    final groups = _categoryFieldGroupsInOrder();
    if (groups.isEmpty) return null;
    for (final g in groups) {
      final fieldsInGroup = _aiCategoryFields.where((f) {
        final fg = f.groupName.trim();
        return fg.isNotEmpty && fg.toLowerCase() == g.toLowerCase();
      });
      for (final f in fieldsInGroup) {
        if (!_isCategoryFieldFilled(f)) return g;
      }
    }
    return groups.last;
  }

  void _syncSelectedGroupToFirstIncompleteIfAny() {
    final target = _firstIncompleteGroupName();
    if (target == null) return;
    final current = (_selectedCategoryFieldsGroup.value ?? '').trim();
    if (current.toLowerCase() == target.toLowerCase()) return;
    _selectedCategoryFieldsGroup.value = target;
  }

  /// Recreate: open Reel type tab first so prefilled values are visible.
  void _selectReelTypeGroupOnRecreate() {
    for (final g in _categoryFieldGroupsInOrder()) {
      if (_isReelTypeGroupName(g)) {
        _selectedCategoryFieldsGroup.value = g;
        return;
      }
    }
    _syncSelectedGroupToFirstIncompleteIfAny();
  }

  void _clearCategoryFieldValue(CategoryFieldModel f) {
    final isStateOrCity =
        _isStateCategoryField(f) || _isCityCategoryField(f);
    if (isStateOrCity || (f.useDropdown && !_isAreaCategoryField(f))) {
      _aiDropdownSelections[f.fieldId] = null;
      return;
    }
    if (f.useRadio) {
      _aiRadioSelections[f.fieldId] = null;
      return;
    }
    if (f.useCheckbox) {
      _aiCheckboxSelections.remove(f.fieldId);
      return;
    }
    _aiCustomFieldControllers[f.fieldId]?.text = '';
  }

  void _clearPrefillForFirstGroupOnRecreate() {
    if (widget.repostSource == null) return;
    if (widget.editExisting) return;
    final groups = _categoryFieldGroupsInOrder();
    if (groups.isEmpty) return;
    final first = groups.first.trim();
    if (first.isEmpty) return;
    final isReelType =
        first.toLowerCase().contains('reel type') ||
        first.toLowerCase().contains('reel_type');
    // If the first group is "Reel type", keep prefilled values.
    if (isReelType) return;
    for (final f in _aiCategoryFields) {
      final g = f.groupName.trim();
      if (g.isNotEmpty && g.toLowerCase() == first.toLowerCase()) {
        _clearCategoryFieldValue(f);
      }
    }
  }

  bool _advanceToNextCategoryFieldsGroupIfAny() {
    // Sequential navigation only: current group -> next group.
    // (Avoids skipping directly to last group.)
    final groups = _categoryFieldGroupsInOrder();
    if (groups.isEmpty) return false;
    final current = (_selectedCategoryFieldsGroup.value ?? '').trim();
    if (current.isEmpty) {
      _selectedCategoryFieldsGroup.value = groups.first;
      return true;
    }
    final idx = groups.indexWhere(
      (g) => g.toLowerCase() == current.toLowerCase(),
    );
    if (idx < 0) {
      _selectedCategoryFieldsGroup.value = groups.first;
      return true;
    }
    if (idx >= groups.length - 1) return false;
    _selectedCategoryFieldsGroup.value = groups[idx + 1];
    return true;
  }

  List<CategoryFieldModel> _visibleCategoryFieldsForValidation() {
    final selected = (_selectedCategoryFieldsGroup.value ?? '').trim();
    if (selected.isEmpty) return _categoryFieldsForSubmit();
    return _aiCategoryFields
        .where((f) {
          final g = f.groupName.trim();
          return g.isEmpty || g.toLowerCase() == selected.toLowerCase();
        })
        .toList(growable: false);
  }

  /// Returns null if validation fails.
  ///
  /// Keys are `field_id` (string). Use [currentGroupOnly] for per-group Next;
  /// use `false` on publish so every group's values are sent in `field_json`.
  /// Use [validateOnlyFirstGroup] for manual flow: required-field errors are
  /// only raised for the first group; other groups' values are collected if
  /// filled but never block submission.
  Map<String, String>? _validateAndCollectAiCategoryFieldValues({
    bool currentGroupOnly = true,
    bool validateOnlyFirstGroup = false,
  }) {
    final allFields = currentGroupOnly
        ? _visibleCategoryFieldsForValidation()
        : _categoryFieldsForSubmit();

    // Determine the first group name when needed.
    final firstGroup = validateOnlyFirstGroup
        ? (_categoryFieldGroupsInOrder().firstOrNull ?? '')
        : '';

    final out = <String, String>{};
    for (final f in allFields) {
      final label = f.fieldLabel.trim().isNotEmpty
          ? f.fieldLabel.trim()
          : 'Field ${f.fieldId}';
      final v = _valueForCategoryField(f);
      final fieldGroup = f.groupName.trim();
      // In manual flow, only enforce required validation for the first group.
      final mustValidate = !validateOnlyFirstGroup ||
          firstGroup.isEmpty ||
          fieldGroup.isEmpty ||
          fieldGroup.toLowerCase() == firstGroup.toLowerCase();
      if (v == null) {
        if (mustValidate) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                f.useDropdown || f.useRadio
                    ? 'Please select $label'
                    : f.useCheckbox
                    ? 'Please select at least one option for $label'
                    : 'Please enter $label',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return null;
        }
        // Non-first-group field is empty — skip it from payload.
        continue;
      }
      out[f.fieldId] = v;
    }
    return out;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.repostSource != null && !_repostBootstrapScheduled) {
      _repostBootstrapScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _bootstrapRepost();
      });
    }
    final cp = context.read<CategoriesProvider>();
    if (!cp.loaded && !cp.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final c = context.read<CategoriesProvider>();
        if (!c.loaded && !c.loading) c.loadCategories();
      });
    }
  }

  String _absoluteReelVideoUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return '';
    if (t.startsWith('http')) return t.replaceAll(' ', '%20');
    return ApiConstants.profilePhotoUrl(t).replaceAll(' ', '%20');
  }

  void _applyRepostFieldValues(ReelModel reel) {
    String norm(String s) =>
        s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    bool containsAny(String label, List<String> keys) {
      final n = norm(label);
      for (final k in keys) {
        if (n.contains(k)) return true;
      }
      return false;
    }

    for (final f in _aiCategoryFields) {
      final label = f.fieldLabel;
      String? val;
      if (containsAny(label, [
            'title',
            'business name',
            'listing title',
            'name',
          ]) &&
          !norm(label).contains('user')) {
        val = reel.reelTitle;
      } else if (containsAny(label, ['price', 'amount', 'cost'])) {
        val = reel.price;
      } else if (containsAny(label, ['description', 'detail', 'about'])) {
        val = reel.description ?? '';
      } else if (!_isFullAddressCategoryField(f) &&
          containsAny(label, ['location', 'address', 'area']) &&
          !containsAny(label, ['state', 'city'])) {
        val = reel.location;
      }
      if (val == null || val.trim().isEmpty) continue;
      final v = val.trim();

      if (f.useDropdown) {
        String? pick;
        for (final opt in f.fieldValues) {
          if (opt.trim().toLowerCase() == v.toLowerCase()) {
            pick = opt;
            break;
          }
        }
        if (pick == null) {
          for (final opt in f.fieldValues) {
            final ol = opt.toLowerCase();
            if (v.toLowerCase().contains(ol) || ol.contains(v.toLowerCase())) {
              pick = opt;
              break;
            }
          }
        }
        if (pick != null) {
          _aiDropdownSelections[f.fieldId] = pick;
        }
      } else if (f.useRadio) {
        for (final opt in f.fieldValues) {
          if (opt.trim().toLowerCase() == v.toLowerCase()) {
            _aiRadioSelections[f.fieldId] = opt;
            break;
          }
        }
      } else if (f.useCheckbox) {
        continue;
      } else {
        _aiCustomFieldControllers[f.fieldId]?.text = v;
      }
    }
  }

  void _applyRepostFieldValuesFromReelFields(ReelModel reel) {
    final byFieldId = <int, String>{};
    for (final rv in reel.reelFields) {
      if (rv.fieldId > 0) byFieldId[rv.fieldId] = rv.fieldValue;
    }
    for (final g in reel.reelFieldsGrouped) {
      for (final rv in g.fields) {
        if (rv.fieldId > 0) byFieldId[rv.fieldId] = rv.fieldValue;
      }
    }

    // The listing's state, from whichever state field it was saved under: the
    // form keeps only one state field, which can have a different id.
    var savedState = '';
    for (final rv in [
      ...reel.reelFields,
      for (final g in reel.reelFieldsGrouped) ...g.fields,
    ]) {
      if (rv.fieldValue.trim().isNotEmpty &&
          _isStateFieldIdOrLabel('${rv.fieldId}', rv.fieldLabel)) {
        savedState = rv.fieldValue.trim();
        break;
      }
    }

    for (final f in _aiCategoryFields) {
      final fid = int.tryParse(f.fieldId) ?? 0;
      if (fid <= 0) continue;
      final raw = byFieldId[fid];

      // State/City are dropdowns fed by the server's state list, not by
      // fieldValues, and are read back from _aiDropdownSelections on save.
      // The saved name used to fall through to a text controller the State
      // dropdown never reads, so edit opened with no state selected.
      if (_isStateCategoryField(f) || _isCityCategoryField(f)) {
        final saved = (raw ?? '').trim().isNotEmpty
            ? raw!.trim()
            : (_isStateCategoryField(f) ? savedState : '');
        if (saved.isNotEmpty) _aiDropdownSelections[f.fieldId] = saved;
        continue;
      }

      if (raw == null || raw.trim().isEmpty) continue;
      final v = raw.trim();

      if (f.useDropdown) {
        String? pick;
        for (final opt in f.fieldValues) {
          if (opt.trim().toLowerCase() == v.toLowerCase()) {
            pick = opt;
            break;
          }
        }
        if (pick == null) {
          for (final opt in f.fieldValues) {
            final ol = opt.toLowerCase();
            if (v.toLowerCase().contains(ol) || ol.contains(v.toLowerCase())) {
              pick = opt;
              break;
            }
          }
        }
        if (pick != null) _aiDropdownSelections[f.fieldId] = pick;
      } else if (f.useRadio) {
        for (final opt in f.fieldValues) {
          if (opt.trim().toLowerCase() == v.toLowerCase()) {
            _aiRadioSelections[f.fieldId] = opt;
            break;
          }
        }
      } else if (f.useCheckbox) {
        final parts = v
            .split(RegExp(r'[,;]\s*'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        final set = <String>{};
        for (final p in parts) {
          for (final opt in f.fieldValues) {
            if (opt.trim().toLowerCase() == p.toLowerCase()) {
              set.add(opt);
              break;
            }
          }
        }
        if (set.isNotEmpty) _aiCheckboxSelections[f.fieldId] = set;
      } else {
        _aiCustomFieldControllers[f.fieldId]?.text = v;
      }
    }
  }

  /// After [_applyRepostFieldValuesFromReelFields], fills any still-empty fields using
  /// top-level listing fields (same heuristics as repost). Improves edit auto-fill when
  /// API omits some values from `reel_fields` but returns them on the reel object.
  void _fillEmptyCategoryFieldsFromReelSummary(ReelModel reel) {
    String norm(String s) =>
        s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    bool containsAny(String label, List<String> keys) {
      final n = norm(label);
      for (final k in keys) {
        if (n.contains(k)) return true;
      }
      return false;
    }

    bool isEmptyField(CategoryFieldModel f) {
      final isStateOrCity =
          _isStateCategoryField(f) || _isCityCategoryField(f);
      if (isStateOrCity || (f.useDropdown && !_isAreaCategoryField(f))) {
        final v = _aiDropdownSelections[f.fieldId]?.trim();
        return v == null || v.isEmpty;
      }
      if (f.useRadio) {
        final v = _aiRadioSelections[f.fieldId]?.trim();
        return v == null || v.isEmpty;
      }
      if (f.useCheckbox) {
        final s = _aiCheckboxSelections[f.fieldId];
        return s == null || s.isEmpty;
      }
      final t = _aiCustomFieldControllers[f.fieldId]?.text.trim() ?? '';
      return t.isEmpty;
    }

    for (final f in _aiCategoryFields) {
      if (!isEmptyField(f)) continue;
      final label = f.fieldLabel;
      String? val;
      if (containsAny(label, [
            'title',
            'business name',
            'listing title',
            'name',
          ]) &&
          !norm(label).contains('user')) {
        val = reel.reelTitle;
      } else if (containsAny(label, ['price', 'amount', 'cost'])) {
        val = reel.price;
      } else if (containsAny(label, ['description', 'detail', 'about'])) {
        val = reel.description ?? '';
      } else if (!_isFullAddressCategoryField(f) &&
          containsAny(label, ['location', 'address', 'area']) &&
          !containsAny(label, ['state', 'city'])) {
        val = reel.location;
      }
      if (val == null || val.trim().isEmpty) continue;
      final v = val.trim();

      if (f.useDropdown) {
        String? pick;
        for (final opt in f.fieldValues) {
          if (opt.trim().toLowerCase() == v.toLowerCase()) {
            pick = opt;
            break;
          }
        }
        if (pick == null) {
          for (final opt in f.fieldValues) {
            final ol = opt.toLowerCase();
            if (v.toLowerCase().contains(ol) || ol.contains(v.toLowerCase())) {
              pick = opt;
              break;
            }
          }
        }
        if (pick != null) _aiDropdownSelections[f.fieldId] = pick;
      } else if (f.useRadio) {
        for (final opt in f.fieldValues) {
          if (opt.trim().toLowerCase() == v.toLowerCase()) {
            _aiRadioSelections[f.fieldId] = opt;
            break;
          }
        }
      } else if (f.useCheckbox) {
        continue;
      } else {
        _aiCustomFieldControllers[f.fieldId]?.text = v;
      }
    }
  }

  Future<void> _bootstrapRepost() async {
    var reel = widget.repostSource;
    if (reel == null || !mounted) return;

    setState(() => _repostBootstrapping = true);

    try {
      final cp = context.read<CategoriesProvider>();
      await _ensureCategoriesLoaded(cp);
      if (!mounted) return;

      if (widget.editExisting) {
        final auth = context.read<AuthProvider>();
        final uid = (auth.user?.id ?? '').trim();
        final detail = await ApiService.getReelDetail(
          reel.id,
          userId: uid.isNotEmpty ? uid : null,
        );
        if (!mounted) return;
        if (detail != null) reel = detail;
      }

      String? catName;
      for (final c in cp.categories) {
        if (c.id == reel.categoryId) {
          catName = c.categoryName;
          break;
        }
      }

      if (catName == null || catName.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Category not found. Continue manually.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
          setState(() {
            _repostBootstrapping = false;
            _method = 'manual';
            _step = 1;
          });
        }
        return;
      }

      final langs = await ApiService.getLanguages();
      final langId = _languageIdFromReel(reel, langs);
      final resolvedLang = _aiLanguageLabelForId(langId, langs);

      final rawFields = await ApiService.getCategoryFields(
        reel.categoryId,
        languageId: langId,
      );
      final fields = _withLocationFallbackFields(rawFields);
      if (!mounted) return;

      // Edit listing always uses the manual-style form + editReel API.
      // Recreate always goes to Create Reel With Us (AI) flow.
      final bool wantsAi = !widget.editExisting;

      _rebuildAiFieldWidgets(fields);
      setState(() {
        _method = wantsAi ? 'ai' : 'manual';
        _category = catName!;
        _categoryLanguageId = langId;
        _aiCategoryFields = fields;
        _aiReelLanguage = resolvedLang;
      });
      _applyRepostFieldValuesFromReelFields(reel);
      _fillEmptyCategoryFieldsFromReelSummary(reel);
      if (!widget.editExisting) {
        _applyRepostFieldValues(reel);
      }
      // Recreate: keep first group empty (user will fill it again).
      _clearPrefillForFirstGroupOnRecreate();
      // Rebuild so dropdown/radio + text controllers reflect changes immediately.
      if (mounted) setState(() {});

      if (widget.editExisting) {
        final previewUrl = _absoluteReelVideoUrl(reel.videoUrl);
        if (!mounted) return;
        setState(() {
          _editPreviewVideoUrl = previewUrl.isNotEmpty ? previewUrl : null;
          _selectedVideoFile = null;
          _repostBootstrapping = false;
          _step = 2;
        });
        _syncSelectedGroupToFirstIncompleteIfAny();
        return;
      }

      // Recreate: open the correct flow (AI vs manual) on the dynamic details step only.
      // User adds / replaces video in the normal upload step later — do not skip to preview.
      _selectReelTypeGroupOnRecreate();
      if (!mounted) return;
      setState(() {
        _repostBootstrapping = false;
        _step = wantsAi ? _aiStepDetails : 2;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not load listing for repost: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        setState(() {
          _repostBootstrapping = false;
          _method = 'manual';
          _step = 1;
        });
      }
    }
  }

  void _goHome() {
    if (widget.embedInDashboard && widget.onSwitchTab != null) {
      widget.onSwitchTab!(0);
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Get.offAll(() => const DashboardScreen(initialIndex: 0));
    }
  }

  Future<void> _publishManualReel() async {
    if (_publishing) return;
    final auth = context.read<AuthProvider>();
    final userId = auth.user?.id ?? '';
    if (userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please log in to publish a reel'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_category.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a category'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      setState(() => _step = 1);
      return;
    }

    final fieldIdMap = _validateAndCollectAiCategoryFieldValues(
      currentGroupOnly: false,
      validateOnlyFirstGroup: true,
    );
    if (fieldIdMap == null) return;
    final fieldMap = _labelToValueFromFieldIds(fieldIdMap);

    final p = _listingPayloadFromCategoryMap(fieldMap);
    final title = p.title;
    final desc = p.description;
    final price = p.price;
    final location = p.location;
    // if (title.isEmpty) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(
    //       content: Text('Add a Title field (or ensure listing has a title) in category details'),
    //       behavior: SnackBarBehavior.floating,
    //     ),
    //   );
    //   setState(() => _step = 2);
    //   return;
    // }
    // if (desc.isEmpty) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(
    //       content: Text('Add a Description (or other text) in category details'),
    //       behavior: SnackBarBehavior.floating,
    //     ),
    //   );
    //   setState(() => _step = 2);
    //   return;
    // }
    // if (price.isEmpty) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(
    //       content: Text('Add a Price field in category details'),
    //       behavior: SnackBarBehavior.floating,
    //     ),
    //   );
    //   setState(() => _step = 2);
    //   return;
    // }
    // if (location.isEmpty) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(
    //       content: Text('Add a Location / Address field in category details'),
    //       behavior: SnackBarBehavior.floating,
    //     ),
    //   );
    //   setState(() => _step = 2);
    //   return;
    // }
    if (widget.editExisting && widget.repostSource != null) {
      final rid = int.tryParse(widget.repostSource!.id) ?? 0;
      if (rid <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Invalid listing'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      final fieldJson = _buildFieldJson(fieldIdMap);
      setState(() => _publishing = true);
      try {
        final res = await ApiService.editReel(
          reelId: rid,
          reelTitle: title,
          description: desc,
          price: price,
          state: '',
          city: '',
          location: location,
          fieldJson: fieldJson,
        );
        if (!mounted) return;
        if (res.success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                res.message.isNotEmpty ? res.message : 'Listing updated',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
          _goHome();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                res.message.isNotEmpty ? res.message : 'Update failed',
              ),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.red,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Update failed: $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
      } finally {
        if (mounted) setState(() => _publishing = false);
      }
      return;
    }

    if (_selectedVideoFile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please upload a video'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      setState(() => _step = 3);
      return;
    }

    final fieldJson = _buildFieldJson(fieldIdMap);
    if (fieldJson.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not build category fields for upload. Try re-selecting the category.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      setState(() => _step = 2);
      return;
    }

    final categories = context.read<CategoriesProvider>().categories;
    String categoryId = '';
    for (final c in categories) {
      if (c.categoryName == _category) {
        categoryId = c.id;
        break;
      }
    }
    if (categoryId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not resolve category. Please re-select category.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      setState(() => _step = 1);
      return;
    }

    final overlay = context.read<ReelUploadOverlayProvider>();
    final myListingsProvider = context.read<MyListingsProvider>();
    final profileProvider = context.read<ProfileProvider>();
    final reelsProvider = context.read<ReelsProvider>();
    final categoriesProvider = context.read<CategoriesProvider>();
    final videoPath = _selectedVideoFile!.path;
    createReelLogUploadStart(
      flow: 'manual',
      categoryId: categoryId,
      categoryName: _category,
      fieldJson: fieldJson,
      videoPath: videoPath,
      languageId: _categoryLanguageId,
    );
    overlay.start(message: 'Uploading reel…');
    // Navigate away immediately; upload continues in background.
    _goHome();
    Future<void>(() async {
      try {
        final result = await ApiService.createReelManual(
          categoryId: categoryId,
          fieldJson: fieldJson,
          video: File(videoPath),
          languageId: _categoryLanguageId,
          isAi: 0,
          reelTitle: _titleForSubmit(fieldIdMap),
        );
        if (result.success) {
          if (result.reelId != null) {
            reelsProvider.setPriorityReelId(result.reelId);
          }
          myListingsProvider.clear();
          await myListingsProvider.refresh(userId);
          await profileProvider.loadProfile(userId);
          overlay.succeed(message: 'Upload done');
          if (result.reelId != null) {
            final sliderCats = categoriesWithAllFirst(categoriesProvider.categories);
            final activeCatName = reelsProvider.activeCategory;
            String catId = '';
            if (activeCatName.isNotEmpty && activeCatName != 'All') {
              for (final c in categoriesProvider.categories) {
                if (c.categoryName == activeCatName) {
                  catId = c.id;
                  break;
                }
              }
            }
            reelsProvider.clearLastLoadedCategoryId();
            await reelsProvider.loadReels(
              catId,
              sliderCats,
              userId: userId,
              priorityReelId: result.reelId,
            );
          }
        } else {
          overlay.fail(message: 'Upload failed');
        }
      } catch (e, st) {
        createReelLogError('upload manual', e, st);
        overlay.fail(message: 'Upload failed');
      }
    });
  }

  /// Called from the Details step submit — saves field values and advances to Upload.
  void _saveAiFormFieldsAndGoToUpload() {
    if (_aiCategoryFields.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This category has no fields. Choose another category or contact support.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final fieldIdMap = _validateAndCollectAiCategoryFieldValues(
      currentGroupOnly: false,
    );
    if (fieldIdMap == null) return;
    final categoryFieldValues = _labelToValueFromFieldIds(fieldIdMap);
    if (categoryFieldValues.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No category fields loaded. Try another category.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    _debugLogDetectedAddressAndContact(categoryFieldValues);
    final subDuration = context.read<SubscriptionsProvider>().current?.plan?.reelDuration ?? 90;
    debugPrint('[CreateReel] navigating to upload step; subReelDuration=$subDuration');
    setState(() {
      _aiSavedCategoryFieldValues = Map<String, String>.from(categoryFieldValues);
      _aiScriptGenTriggered = false;
      _selectedVideoFile = null;
      _aiMergedVideoPath = null;
      // Clamp selected duration to what the plan allows.
      if (_aiTotalDurationSec > subDuration) {
        _aiTotalDurationSec = subDuration;
      }
      _step = _aiStepUpload;
    });
  }

  /// Called automatically when the Script step is shown — generates script based on actual video duration.
  static const String _aiConsentKey = 'ai_services_consent_v1';

  /// Guideline 5.1.2: ask once before listing details go to the AI services.
  Future<bool> _ensureAiConsent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_aiConsentKey) == true) return true;
      if (!mounted) return false;
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Use AI for your reel?'),
          content: const Text(
            'To write your script and voice-over, ReelBharat sends your '
            'listing title, description, location and category details to '
            'Google Gemini (script) and Sarvam AI (voice). They are used only '
            'to create this reel. Do not include personal details you do not '
            'want shared.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Not now'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Agree'),
            ),
          ],
        ),
      );
      if (ok == true) await prefs.setBool(_aiConsentKey, true);
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _submitAiFormToGemini() async {
    if (_category.isEmpty || _aiSavedCategoryFieldValues.isEmpty) return;
    if (!await _ensureAiConsent()) return;

    final categoryFieldValues = _aiSavedCategoryFieldValues;
    final listing = _listingPayloadFromCategoryMap(categoryFieldValues);
    final name = listing.title;
    final address = listing.location.isNotEmpty ? listing.location : '';
    var details = listing.description;
    if (details.isEmpty) {
      details = categoryFieldValues.entries
          .map((e) => '${e.key}: ${e.value}')
          .join('\n');
    }

    final videoDurationSec = _aiGridUsedSecondsTotal;
    debugPrint('[CreateReelWithUs] script gen — video: ${videoDurationSec}s, language: $_aiReelLanguage, voice: $_aiVoiceGender');

    var completed = false;
    setState(() => _aiScriptLoading = true);
    _startAiProgress(
      stages: const [
        _AiProgressStage(
          key: _AiProgressKeys.script,
          title: 'Generating Script',
          helperText: 'Creating your reel script...',
          tickEvery: Duration(seconds: 1),
        ),
      ],
    );
    try {
      final script = await GeminiService.generateReelScript(
        categoryName: _category,
        name: name,
        address: address,
        details: details,
        reelDurationSeconds: videoDurationSec,
        voiceGender: _aiVoiceGender,
        scriptLanguage: _aiReelLanguage,
        categoryFieldValues: categoryFieldValues,
      );
      if (!mounted) return;
      _scriptAfterAiController.text = script;
      setState(() {});
      completed = true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              "We couldn't write a script right now. Please try again in a "
              'moment, or type your own script.',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (completed) _completeAiProgress();
      _clearAiProgress();
      if (mounted) setState(() => _aiScriptLoading = false);
    }
  }

  String _normalizeFieldLabelForDetect(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[_\-]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  bool _containsAnyKeyword(String haystack, List<String> keywords) {
    for (final k in keywords) {
      if (haystack.contains(k)) return true;
    }
    return false;
  }

  ({
    String? addressLabel,
    String? addressValue,
    String? contactLabel,
    String? contactValue,
  })
  _detectAddressAndContactFields(Map<String, String> categoryFieldValues) {
    final addressKeywords = <String>[
      // English
      'address',
      'full address',
      // Hindi — traditional translations
      'पता',
      'पूरा पता',
      // Hindi — phonetic transliterations of English (what the API sends)
      'एड्रेस',
      'फुल एड्रेस',
      // Gujarati — traditional
      'સરનામું',
      'પૂરું સરનામું',
      // Gujarati — phonetic transliterations of English (what the API sends)
      'એડ્રેસ',
      'ફુલ એડ્રેસ',
      // Marathi
      'पत्ता',
      'पूर्ण पत्ता',
    ];

    final contactKeywords = <String>[
      // English
      'contact',
      'contact number',
      'mobile',
      // Hindi — traditional translations
      'संपर्क',
      'सम्पर्क',
      'मोबाइल',
      // Hindi — phonetic transliterations of English (what the API sends)
      'कॉन्टैक्ट',
      'कॉन्टैक्ट नंबर',
      'कॉन्टेक्ट',
      'कॉन्टेक्ट नंबर',
      // Gujarati — traditional
      'સંપર્ક',
      'મોબાઇલ',
      'મોબાઈલ',
      // Gujarati — phonetic transliterations of English (what the API sends)
      'કોન્ટેક્ટ',
      'કોન્ટૅક્ટ',
      'કૉન્ટૅક્ટ',
      'કોન-ટેક્ટ',
      'કૉન-ટૅક્ટ',
      // Marathi
      'संपर्क',
      'मोबाईल',
      'मोबाइल',
    ];

    String? detectedAddressLabel;
    String? detectedAddressValue;
    String? detectedContactLabel;
    String? detectedContactValue;

    for (final entry in categoryFieldValues.entries) {
      final rawLabel = entry.key.trim();
      final rawValue = entry.value.trim();
      if (rawLabel.isEmpty || rawValue.isEmpty) continue;

      final label = _normalizeFieldLabelForDetect(rawLabel);
      final isAddress = _containsAnyKeyword(label, addressKeywords);
      final isContact = _containsAnyKeyword(label, contactKeywords);

      if (isAddress && detectedAddressLabel == null) {
        detectedAddressLabel = rawLabel;
        detectedAddressValue = rawValue;
      }
      if (isContact && detectedContactLabel == null) {
        detectedContactLabel = rawLabel;
        detectedContactValue = rawValue;
      }
    }

    return (
      addressLabel: detectedAddressLabel,
      addressValue: detectedAddressValue,
      contactLabel: detectedContactLabel,
      contactValue: detectedContactValue,
    );
  }

  void _debugLogDetectedAddressAndContact(
    Map<String, String> categoryFieldValues,
  ) {
    final detected = _detectAddressAndContactFields(categoryFieldValues);

    debugPrint('[CreateReelWithUs] detect — all fields: $categoryFieldValues');
    if (detected.addressLabel != null) {
      debugPrint(
        '[CreateReelWithUs] detect — address field: "${detected.addressLabel}" => "${detected.addressValue}"',
      );
    } else {
      debugPrint('[CreateReelWithUs] detect — address field: NOT FOUND');
    }

    if (detected.contactLabel != null) {
      debugPrint(
        '[CreateReelWithUs] detect — contact field: "${detected.contactLabel}" => "${detected.contactValue}"',
      );
    } else {
      debugPrint('[CreateReelWithUs] detect — contact field: NOT FOUND');
    }
  }

  Future<void> _generateAudio() async {
    final text = _scriptAfterAiController.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Script is empty'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final langCode = SarvamConstants.languageCodeFor(_aiReelLanguage);
    final speaker = _aiVoiceSpeaker;

    var completed = false;
    setState(() => _ttsLoading = true);
    _startAiProgress(
      stages: const [
        _AiProgressStage(
          key: _AiProgressKeys.audio,
          title: 'Generating Audio',
          helperText: 'Building voiceover from your script...',
          tickEvery: Duration(seconds: 1),
        ),
      ],
    );
    try {
      final audioPath = await SarvamTtsService.synthesize(
        text: text,
        languageCode: langCode,
        speaker: speaker,
        // Same pace for both voices: the female 1.1 shortened the voiceover by
        // ~9% and helped leave silence at the end. Length is fitted to the
        // video later by VideoAudioMergeService.fitAudioToVideoDuration.
        pace: 1.0,
      );
      if (!mounted) return;
      setState(() {
        _aiAudioPath = audioPath;
        _step = _aiStepVoicePreview;
      });
      // ── DEBUG: probe and log generated audio duration ──────────────────────
      VideoAudioMergeService.probeMediaDurationMs(audioPath).then((ms) {
        if (ms != null) {
          final secs = ms / 1000.0;
          debugPrint(
            '[Sarvam] Audio duration: ${secs.toStringAsFixed(2)}s  '
            '(video duration: ${_aiGridUsedSecondsTotal}s)',
          );
        } else {
          debugPrint('[Sarvam] Audio duration: could not probe');
        }
      });
      // ── END DEBUG ───────────────────────────────────────────────────────────
      completed = true;
    } catch (e) {
      if (mounted) {
        // The service throws Exception(<backend message>) — show just that.
        final reason = e.toString().replaceFirst(RegExp(r'^Exception: '), '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Voice generation failed: $reason'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (completed) _completeAiProgress();
      _clearAiProgress();
      if (mounted) setState(() => _ttsLoading = false);
    }
  }

  Future<void> _mergeAiVideoAndAudio() async {
    final video = _selectedVideoFile;
    final audio = _aiAudioPath;
    if (video == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select a video in the previous step'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (audio == null || audio.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No AI audio found. Go back and generate audio.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (kIsWeb) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Merge runs on Android, iOS, or macOS — not in the browser.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _aiMergeLoading = true;
      _aiMergeFailed = false;
      _aiHookScriptOffsetSec = 0;
    });
    // Delete any leftover stable files from a previous merge attempt.
    try {
      final stableDir = await getApplicationDocumentsDirectory();
      for (final f in stableDir.listSync().whereType<File>()) {
        if (f.path.split('/').last.startsWith('reel_final_')) {
          await f.delete();
        }
      }
    } catch (_) {}
    var completed = false;
    _clearAiProgress();
    _setAiProgress(
      const _AiProgressState(
        stageKey: _AiProgressKeys.mergingAudio,
        stageTitle: 'Preparing Final Video',
        helperText: 'Extending video if needed...',
        progress: 10,
      ),
    );
    try {
      // Stretch/compress the voiceover onto the video length first, so the reel
      // neither ends in silence nor needs filler video for a small overshoot.
      final fittedAudio = await VideoAudioMergeService.fitAudioToVideoDuration(
        audioPath: audio,
        videoPath: video.path,
      );

      final videoPathForMerge =
          await VideoAudioMergeService.padVideoWithFillerIfAudioLonger(
        videoPath: video.path,
        audioPath: fittedAudio,
      );
      if (mounted) {
        _setAiProgress(
          const _AiProgressState(
            stageKey: _AiProgressKeys.mergingAudio,
            stageTitle: 'Preparing Final Video',
            helperText: 'Syncing voiceover with video...',
            progress: 45,
          ),
        );
      }
      var path = await VideoAudioMergeService.mergeVideoWithAudio(
        videoPath: videoPathForMerge,
        audioPath: fittedAudio,
      );
      if (!mounted) return;
      final hookUrl = _selectedHookVideoUrl?.trim();
      var hookOffsetSec = 0.0;
      if (hookUrl != null && hookUrl.isNotEmpty) {
        // Step 1: download hook from S3
        if (mounted) {
          _setAiProgress(
            const _AiProgressState(
              stageKey: _AiProgressKeys.mergingAudio,
              stageTitle: 'Preparing Final Video',
              helperText: 'Downloading hook video...',
              progress: 68,
            ),
          );
        }
        final hookPath = await _downloadHookVideoToTemp(hookUrl);

        // Step 2: prepend hook to main video
        if (mounted) {
          _setAiProgress(
            const _AiProgressState(
              stageKey: _AiProgressKeys.mergingAudio,
              stageTitle: 'Preparing Final Video',
              helperText: 'Adding hook intro...',
              progress: 76,
            ),
          );
        }
        final prepend = await VideoAudioMergeService.prependHookVideoAfterAudioMerge(
          mergedVideoWithAudioPath: path,
          hookVideoPath: hookPath,
        );
        // Clean up downloaded temp file
        try { await File(hookPath).delete(); } catch (_) {}
        path = prepend.path;
        hookOffsetSec = prepend.hookOffsetSec;
      }
      if (!mounted) return;
      final detected = _detectAddressAndContactFields(
        _aiSavedCategoryFieldValues,
      );
      final overlayAddress = detected.addressValue?.trim() ?? '';
      final overlayContact = detected.contactValue?.trim() ?? '';
      if (mounted) {
        _setAiProgress(
          const _AiProgressState(
            stageKey: _AiProgressKeys.preparingFinalVideo,
            stageTitle: 'Preparing Final Video',
            helperText: 'Applying text overlay...',
            progress: 92,
          ),
        );
      }
      try {
        if (overlayAddress.isNotEmpty || overlayContact.isNotEmpty) {
          path = await VideoAudioMergeService.applyDrawTextHelloWorldOverlay(
            inputPath: path,
            address: overlayAddress,
            contact: overlayContact,
          );
        } else {
          debugPrint(
            '[CreateReel] overlay skipped: no detected address/contact in saved fields',
          );
        }
        if (mounted) {
          _setAiProgress(
            const _AiProgressState(
              stageKey: _AiProgressKeys.preparingFinalVideo,
              stageTitle: 'Preparing Final Video',
              helperText: 'Done',
              progress: 99,
            ),
          );
        }
      } catch (e, st) {
        debugPrint('[CreateReel] address/contact overlay: $e\n$st');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Could not add address/contact label. Using merged video without it.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }

      if (!mounted) return;
      final finalFileExists = File(path).existsSync();
      final finalFileSize = finalFileExists ? File(path).lengthSync() : 0;
      debugPrint('[Merge] final path=$path  exists=$finalFileExists  size=$finalFileSize');

      // Copy from cache (volatile) → app documents dir (stable, never auto-cleared by OS).
      final stableDir = await getApplicationDocumentsDirectory();
      final stablePath =
          '${stableDir.path}/reel_final_${DateTime.now().millisecondsSinceEpoch}.mp4';
      await File(path).copy(stablePath);
      debugPrint('[Merge] copied to stable path=$stablePath');
      // Clean up the cache file now that we have the stable copy.
      try { await File(path).delete(); } catch (_) {}

      if (!mounted) return;
      setState(() {
        _aiMergedVideoPath = stablePath;
        _aiHookScriptOffsetSec = hookOffsetSec;
        _aiMergeFailed = false;
      });
      completed = true;
    } catch (e) {
      if (mounted) {
        setState(() => _aiMergeFailed = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not prepare video: $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (completed) _completeAiProgress();
      _clearAiProgress();
      if (mounted) setState(() => _aiMergeLoading = false);
    }
  }

  ({String title, String description, String price, String location})
  _aiListingPayloadForPublish() {
    return _listingPayloadFromCategoryMap(_aiSavedCategoryFieldValues);
  }

  Future<void> _publishAiReel() async {
    if (_publishing) return;
    final auth = context.read<AuthProvider>();
    final userId = auth.user?.id ?? '';
    if (userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please log in to publish'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final mergedPath = _aiMergedVideoPath;
    debugPrint('[Publish] _aiMergedVideoPath = $mergedPath');
    if (mergedPath == null || mergedPath.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Final video is not ready yet'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final videoFile = File(mergedPath);
    final fileExists = videoFile.existsSync();
    final fileSize = fileExists ? videoFile.lengthSync() : 0;
    debugPrint('[Publish] file exists=$fileExists  size=$fileSize bytes  path=$mergedPath');
    if (!fileExists) {
      // List temp dir to see what files are there
      try {
        final tmp = await getTemporaryDirectory();
        final files = tmp.listSync().whereType<File>().map((f) => f.path.split('/').last).toList();
        debugPrint('[Publish] temp dir files (${files.length}): $files');
      } catch (e) {
        debugPrint('[Publish] could not list temp dir: $e');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Video file missing. Try preparing again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_category.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Category missing'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final categoryId = _categoryIdForName(_category);
    if (categoryId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not resolve category'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final aiFieldIdMap = <String, String>{};
    for (final f in _categoryFieldsForSubmit()) {
      final label = f.fieldLabel.trim();
      final key = label.isNotEmpty ? label : 'Field ${f.fieldId}';
      final v = (_aiSavedCategoryFieldValues[key] ?? '').trim();
      if (v.isNotEmpty) aiFieldIdMap[f.fieldId] = v;
    }
    final fieldJson = _buildFieldJson(aiFieldIdMap);
    if (fieldJson.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Category field data is missing. Go back and fill the form again.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // if (_aiListingPayloadForPublish().title.isEmpty) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(content: Text('Please add a title (listing name or Title field)'), behavior: SnackBarBehavior.floating),
    //   );
    //   return;
    // }
    // if (p.description.isEmpty) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(content: Text('Please add a description'), behavior: SnackBarBehavior.floating),
    //   );
    //   return;
    // }
    // if (p.location.isEmpty) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     const SnackBar(content: Text('Please add a location (address or Location field)'), behavior: SnackBarBehavior.floating),
    //   );
    //   return;
    // }

    final overlay = context.read<ReelUploadOverlayProvider>();
    final myListingsProvider = context.read<MyListingsProvider>();
    final profileProvider = context.read<ProfileProvider>();
    final reelsProvider = context.read<ReelsProvider>();
    final categoriesProvider = context.read<CategoriesProvider>();
    createReelLogUploadStart(
      flow: 'ai',
      categoryId: categoryId,
      categoryName: _category,
      fieldJson: fieldJson,
      videoPath: mergedPath,
      languageId: _categoryLanguageId,
      isAi: 1,
    );
    overlay.start(message: 'Uploading reel…');
    _goHome();
    Future<void>(() async {
      try {
        final result = await ApiService.createReelManual(
          categoryId: categoryId,
          fieldJson: fieldJson,
          video: videoFile,
          languageId: _categoryLanguageId,
          isAi: 1,
          script: '',
          reelTitle: _titleForSubmit(aiFieldIdMap),
        );
        if (result.success) {
          if (result.reelId != null) {
            reelsProvider.setPriorityReelId(result.reelId);
          }
          myListingsProvider.clear();
          await myListingsProvider.refresh(userId);
          await profileProvider.loadProfile(userId);
          overlay.succeed(message: 'Upload done');
          // Clean up the stable merged file now that upload is complete.
          try { await File(mergedPath).delete(); } catch (_) {}
          if (result.reelId != null) {
            final sliderCats = categoriesWithAllFirst(categoriesProvider.categories);
            final activeCatName = reelsProvider.activeCategory;
            String catId = '';
            if (activeCatName.isNotEmpty && activeCatName != 'All') {
              for (final c in categoriesProvider.categories) {
                if (c.categoryName == activeCatName) {
                  catId = c.id;
                  break;
                }
              }
            }
            reelsProvider.clearLastLoadedCategoryId();
            await reelsProvider.loadReels(
              catId,
              sliderCats,
              userId: userId,
              priorityReelId: result.reelId,
            );
          }
        } else {
          overlay.fail(message: 'Upload failed');
        }
      } catch (e, st) {
        createReelLogError('upload ai', e, st);
        overlay.fail(message: 'Upload failed');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_subscriptionChecking) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: const SafeArea(child: Center(child: CircularProgressIndicator())),
      );
    }
    if (!_subscriptionAllowed) {
      // Will redirect to SubscriptionScreen.
      return const SizedBox.shrink();
    }
    if (widget.repostSource != null && _repostBootstrapping) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: AppColors.primary),
              SizedBox(height: 16.h),
              Text(
                widget.editExisting ? 'Loading listing…' : 'Preparing repost…',
                style: GoogleFonts.spaceGrotesk(
                  fontSize: 14.sp,
                  color: context.themeMutedFg,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_method == null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          _goHome();
        },
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: MobileLayout(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: 24.w).copyWith(
                    bottom: MediaQuery.of(context).viewInsets.bottom + 32.h,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: 34.h),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: BackButtonApp(onPressed: _goHome),
                        ),
                        SizedBox(height: 20.h),
                        Text(
                          'Create Reel',
                          style: GoogleFonts.outfit(
                            fontSize: 28.sp,
                            fontWeight: FontWeight.w800,
                            color: context.themeFg,
                          ),
                        ),
                        SizedBox(height: 8.h),
                        Text(
                          "Choose how you'd like to create your listing",
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: 14.sp,
                            color: context.themeMutedFg,
                          ),
                        ),
                        SizedBox(height: 24.h),
                        _MethodCard(
                          icon: Icons.upload_rounded,
                          title: 'Upload Manually',
                          desc: 'Upload your own video, add details & publish',
                          subtitle: 'Video • Watermark applied',
                          isGradient: false,
                          onTap: () => setState(() {
                            _method = 'manual';
                            _step = 1;
                            _clearAiCategoryFieldsState();
                          }),
                        ),
                        SizedBox(height: 16.h),
                        _MethodCard(
                          icon: Icons.auto_awesome_rounded,
                          title: 'Create Reel With Us',
                          desc:
                              'Select template, add images & let create your reel',
                          subtitle: 'Audio merge • Watermark • Overlays',
                          isGradient: true,
                          onTap: () async {
                            final ok = await _checkSubscription();
                            if (!ok) return;
                            setState(() {
                              _method = 'ai';
                              _step = 1;
                              _aiTotalDurationSec = 60;
                              _selectedHookVideoId = null;
                              _selectedHookVideoUrl = null;
                              _aiGridVideos.fillRange(
                                0,
                                _kAiUploadSlotCount,
                                null,
                              );
                              _aiGridSecs.fillRange(0, _kAiUploadSlotCount, 0);
                              _aiMergedVideoPath = null;
                              _aiHookScriptOffsetSec = 0;
                              _aiMergeFailed = false;
                              _selectedVideoFile = null;
                              _aiAudioPath = null;
                              _clearAiCategoryFieldsState();
                            });
                          },
                        ),
                        SizedBox(height: 24.h),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    final steps = _method == 'manual'
        ? ['Category', 'Details', 'Upload', 'Preview']
        : ['Category', 'Details', 'Video', 'Script', 'Voice', 'Publish'];
    final currentStepName = _step <= steps.length ? steps[_step - 1] : '';
    final showUploadSegmentSticky =
        _method == 'ai' && _step == _aiStepUpload;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _goHome();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Center(
            child: MobileLayout(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 8.h),
                    child: Row(
                      children: [
                        BackButtonApp(
                          onPressed: () {
                            if (_step > 1) {
                              final clearAiFields =
                                  _step == 2 &&
                                  (_method == 'ai' || _method == 'manual') &&
                                  !widget.editExisting;
                              setState(() {
                                _step--;
                                if (clearAiFields) {
                                  _clearAiCategoryFieldsState();
                                }
                              });
                            } else {
                              setState(() => _method = null);
                            }
                          },
                        ),
                        SizedBox(width: 12.w),
                        Expanded(
                          child: Row(
                            children: List.generate(
                              steps.length,
                              (i) => Expanded(
                                child: Container(
                                  margin: EdgeInsets.symmetric(horizontal: 2.w),
                                  height: 4.h,
                                  decoration: BoxDecoration(
                                    color: i < _step
                                        ? AppColors.primary
                                        : context.themeOutline,
                                    borderRadius: BorderRadius.circular(2.r),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.w),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        currentStepName,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                  if (widget.repostSource != null &&
                      !widget.editExisting &&
                      _method == 'ai') ...[
                    Padding(
                      padding: EdgeInsets.fromLTRB(24.w, 8.h, 24.w, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 8.h,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12.r),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 18.sp,
                                color: AppColors.primary,
                              ),
                              SizedBox(width: 8.w),
                              Text(
                                'Create Reel With Us',
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (showUploadSegmentSticky) ...[
                    SizedBox(height: 10.h),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24.w),
                      child: _SegmentDurationStickyBar(
                        totalLimitSec: _aiTotalDurationSec,
                        usedSec: _aiGridUsedSecondsTotal,
                      ),
                    ),
                  ],
                  SizedBox(height: 16.h),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          padding: EdgeInsets.symmetric(horizontal: 24.w)
                              .copyWith(
                                bottom:
                                    MediaQuery.of(context).viewInsets.bottom +
                                    32.h,
                              ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: _buildStepContent(),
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
      ),
    );
  }

  Widget _buildStepContent() {
    if (_step == 1) {
      final categories = context.watch<CategoriesProvider>().categories;
      return _CategoryStep(
        categories: categories,
        category: _category,
        nextLoading: _aiCategoryNavLoading,
        onSelect: (v) => setState(() => _category = v),
        onNext: () {
          if (_category.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Please select a category'),
                behavior: SnackBarBehavior.floating,
              ),
            );
            return;
          }
          _loadAiCategoryFieldsAndGoToDetails();
        },
      );
    }
    if (_method == 'manual') {
      if (_step == 2) {
        return _ManualDynamicDetailsStep(
          selectedCategoryName: _category,
          formLanguage: _aiReelLanguage,
          categoryFields: _aiCategoryFields,
          customFieldControllers: _aiCustomFieldControllers,
          dropdownSelections: _aiDropdownSelections,
          radioSelections: _aiRadioSelections,
          checkboxSelections: _aiCheckboxSelections,
          selectedGroupListenable: _selectedCategoryFieldsGroup,
          nextLabel: widget.editExisting ? 'Save' : 'Next',
          nextLoading: widget.editExisting && _publishing,
          onDropdownChanged: (fieldId, value) =>
              setState(() => _aiDropdownSelections[fieldId] = value),
          onRadioChanged: (fieldId, value) =>
              setState(() => _aiRadioSelections[fieldId] = value),
          onCheckboxChanged: (fieldId, option, selected) => setState(() {
            final s = _aiCheckboxSelections.putIfAbsent(
              fieldId,
              () => <String>{},
            );
            if (selected) {
              s.add(option);
            } else {
              s.remove(option);
            }
          }),
          onNext: () {
            if (_aiCategoryFields.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'This category has no fields. Choose another category or contact support.',
                  ),
                  behavior: SnackBarBehavior.floating,
                ),
              );
              return;
            }
            if (_validateAndCollectAiCategoryFieldValues() == null) return;
            // Manual flow: validate only the current (first) group, then proceed.
            // User is not required to fill all groups.
            if (widget.editExisting && widget.repostSource != null) {
              _publishManualReel();
              return;
            }
            setState(() => _step++);
          },
        );
      }
      if (_step == 3) {
        return _UploadStep(
          isAi: false,
          selectedVideo: _selectedVideoFile,
          onVideoSelected: (v) => setState(() => _selectedVideoFile = v),
          onNext: () async {
            if (!mounted) return;
            setState(() => _step++);
          },
        );
      }
      if (_step == 4) {
        final net = (_editPreviewVideoUrl ?? '').trim();
        return _PreviewStep(
          videoFile: _selectedVideoFile,
          networkVideoUrl:
              widget.editExisting &&
                  _selectedVideoFile == null &&
                  net.isNotEmpty
              ? net
              : null,
          saveEdits: widget.editExisting,
          loading: _publishing,
          onPublish: _publishManualReel,
        );
      }
    } else {
      if (_step == _aiStepDetails) {
        return _AiEventDetailsStep(
          selectedCategoryName: _category,
          categoryFields: _aiCategoryFields,
          customFieldControllers: _aiCustomFieldControllers,
          dropdownSelections: _aiDropdownSelections,
          radioSelections: _aiRadioSelections,
          checkboxSelections: _aiCheckboxSelections,
          selectedGroupListenable: _selectedCategoryFieldsGroup,
          scriptLanguageLabel: _aiReelLanguage,
          voiceGender: _aiVoiceGender,
          voiceSpeaker: _aiVoiceSpeaker,
          loading: _aiScriptLoading,
          progressListenable: _aiProgress,
          onVoiceChanged: (v) => setState(() {
            _aiVoiceGender = v;
            _aiVoiceSpeaker = SarvamConstants.defaultSpeakerFor(v);
          }),
          onVoiceSpeakerChanged: (s) => setState(() => _aiVoiceSpeaker = s),
          onDropdownChanged: (fieldId, value) =>
              setState(() => _aiDropdownSelections[fieldId] = value),
          onRadioChanged: (fieldId, value) =>
              setState(() => _aiRadioSelections[fieldId] = value),
          onCheckboxChanged: (fieldId, option, selected) => setState(() {
            final s = _aiCheckboxSelections.putIfAbsent(
              fieldId,
              () => <String>{},
            );
            if (selected) {
              s.add(option);
            } else {
              s.remove(option);
            }
          }),
          onSubmit: () {
            if (_validateAndCollectAiCategoryFieldValues() == null) return;
            if (_advanceToNextCategoryFieldsGroupIfAny()) {
              setState(() {});
              return;
            }
            _saveAiFormFieldsAndGoToUpload();
          },
        );
      }
      if (_step == _aiStepScript) {
        return _AiScriptStep(
          scriptController: _scriptAfterAiController,
          reelLanguage: _aiReelLanguage,
          voiceGender: _aiVoiceGender,
          scriptLoading: _aiScriptLoading,
          ttsLoading: _ttsLoading,
          progressListenable: _aiProgress,
          onAutoGenerateScript: _submitAiFormToGemini,
          onGenerateAudio: _generateAudio,
        );
      }
      if (_step == _aiStepVoicePreview) {
        if (_aiAudioPath == null) {
          return const Center(
            child: Text('No audio yet. Go back and generate audio.'),
          );
        }
        return _AiAudioPreviewStep(
          audioPath: _aiAudioPath!,
          onNext: () => setState(() => _step = _aiStepPublish),
        );
      }
      if (_step == _aiStepUpload) {
        return _UploadStep(
          isAi: true,
          selectedVideo: _selectedVideoFile,
          selectedVideoSec: 0,
          aiTotalDurationSec: _aiTotalDurationSec,
          onDurationChanged: (v) => setState(() => _aiTotalDurationSec = v),
          aiGridVideos: _aiGridVideos,
          aiGridSecs: _aiGridSecs,
          aiBusy: _aiSegmentMergeBusy,
          progressListenable: _aiProgress,
          onAiGridVideoSelected: (slot, v) => _setAiGridVideo(slot, v),
          onAiGridSlotClear: _clearAiGridSlot,
          selectedHookVideoUrl: _selectedHookVideoUrl,
          onHookVideoTap: _openHookVideoPicker,
          onNext: _continueAfterAiUpload,
        );
      }
      if (_step == _aiStepPublish) {
        return _AiFinalizeReelStep(
          videoFile: _selectedVideoFile,
          audioPath: _aiAudioPath,
          mergedVideoPath: _aiMergedVideoPath,
          mergeBusy: _aiMergeLoading,
          mergeFailed: _aiMergeFailed,
          uploadBusy: _publishing,
          progressListenable: _aiProgress,
          onAutoMerge: _mergeAiVideoAndAudio,
          onRetryMerge: _mergeAiVideoAndAudio,
          onUpload: _publishAiReel,
          onCancel: _goHome,
          reelTitle: _aiListingPayloadForPublish().title.isNotEmpty
              ? _aiListingPayloadForPublish().title
              : _category,
        );
      }
    }
    return const SizedBox.shrink();
  }
}

/// Renders `/get-category-fields` only: Dropdown, Radio, Checkbox (multi), or Text (multiline).
class _CategoryDynamicFieldsList extends StatefulWidget {
  const _CategoryDynamicFieldsList({
    required this.categoryFields,
    required this.customFieldControllers,
    required this.dropdownSelections,
    required this.radioSelections,
    required this.checkboxSelections,
    required this.formLanguage,
    required this.onDropdownChanged,
    required this.onRadioChanged,
    required this.onCheckboxChanged,
    this.selectedGroupListenable,
    this.hideReelTypeGroup = false,
    this.showOnlyFirstGroup = false,
  });

  final List<CategoryFieldModel> categoryFields;
  final String formLanguage;
  final Map<String, TextEditingController> customFieldControllers;
  final Map<String, String?> dropdownSelections;
  final Map<String, String?> radioSelections;
  final Map<String, Set<String>> checkboxSelections;
  final void Function(String fieldId, String? value) onDropdownChanged;
  final void Function(String fieldId, String? value) onRadioChanged;
  final void Function(String fieldId, String option, bool selected)
  onCheckboxChanged;
  final ValueNotifier<String?>? selectedGroupListenable;

  /// In recreate mode, we hide the "Reel type" group from the form, while
  /// keeping its prefilled values.
  final bool hideReelTypeGroup;

  /// When true (manual flow), only the first group is shown and the tab
  /// picker is hidden. Other groups are not required.
  final bool showOnlyFirstGroup;

  @override
  State<_CategoryDynamicFieldsList> createState() =>
      _CategoryDynamicFieldsListState();
}

class _CategoryDynamicFieldsListState
    extends State<_CategoryDynamicFieldsList> {
  List<StateModel> _states = const [];
  bool _loadingStates = false;
  String? _selectedGroup;
  VoidCallback? _selectedGroupListener;
  /// One focus node per Places-backed area field — sharing a single node across
  /// multiple fields causes wrong updates when Location + Area both match "area".
  final Map<String, FocusNode> _areaFocusByFieldId = {};
  AreaGeoBias? _areaBias;
  bool _areaGeoLoading = false;

  String _labelFor(CategoryFieldModel f) => f.fieldLabel.trim().isNotEmpty
      ? f.fieldLabel.trim()
      : 'Field ${f.fieldId}';

  String _labelForUi(CategoryFieldModel f) {
    var base = _labelFor(f);
    if (_isStateField(f) && _isNativeRajyaStateField(f)) {
      base = _stateFieldDisplayLabel(widget.formLanguage);
    }
    return f.isRequired ? '$base *' : base;
  }

  bool _isStateField(CategoryFieldModel f) => _isStateCategoryField(f);

  bool _isAreaField(CategoryFieldModel f) => _isAreaCategoryField(f);

  /// Google Places widget only on the canonical Area row (`field_id` 116) when
  /// the category also has a separate Location field — avoids two Places fields
  /// sharing one [FocusNode] and cross-updating other inputs.
  bool _useGooglePlacesAreaWidget(CategoryFieldModel f) {
    if (!_isAreaField(f)) return false;
    final all = widget.categoryFields;
    final hasDedicatedArea = all.any((x) => x.fieldId.trim() == '116');
    if (hasDedicatedArea) {
      return f.fieldId.trim() == '116';
    }
    return true;
  }

  FocusNode _areaFocusFor(String fieldId) {
    final id = fieldId.trim().isEmpty ? '_unknown_' : fieldId.trim();
    return _areaFocusByFieldId.putIfAbsent(id, FocusNode.new);
  }

  void _pruneAreaFocusNodes() {
    final keep = <String>{};
    for (final x in widget.categoryFields) {
      if (_useGooglePlacesAreaWidget(x)) {
        final id = x.fieldId.trim().isEmpty ? '_unknown_' : x.fieldId.trim();
        keep.add(id);
      }
    }
    final remove = _areaFocusByFieldId.keys.where((k) => !keep.contains(k)).toList();
    for (final k in remove) {
      _areaFocusByFieldId.remove(k)?.dispose();
    }
  }

  bool _isReelTypeGroupName(String g) {
    final n = g.trim().toLowerCase();
    return n.contains('reel type') || n.contains('reel_type');
  }

  bool get _needsStateApi =>
      widget.categoryFields.any(_isStateField);

  @override
  void initState() {
    super.initState();
    _initSelectedGroup();
    _bindSelectedGroupListener();
    if (_needsStateApi) {
      _loadStates();
    }
  }

  void _bindSelectedGroupListener() {
    final ln = widget.selectedGroupListenable;
    if (ln == null) return;
    _selectedGroupListener = () {
      final v = ln.value;
      if (!mounted) return;
      setState(() => _selectedGroup = v);
    };
    ln.addListener(_selectedGroupListener!);
    // Ensure initial sync.
    _selectedGroup = ln.value ?? _selectedGroup;
  }

  @override
  void didUpdateWidget(covariant _CategoryDynamicFieldsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedGroupListenable != widget.selectedGroupListenable) {
      if (oldWidget.selectedGroupListenable != null &&
          _selectedGroupListener != null) {
        oldWidget.selectedGroupListenable!.removeListener(
          _selectedGroupListener!,
        );
      }
      _selectedGroupListener = null;
      _bindSelectedGroupListener();
    }
    _pruneAreaFocusNodes();
  }

  @override
  void dispose() {
    if (widget.selectedGroupListenable != null &&
        _selectedGroupListener != null) {
      widget.selectedGroupListenable!.removeListener(_selectedGroupListener!);
    }
    for (final n in _areaFocusByFieldId.values) {
      n.dispose();
    }
    _areaFocusByFieldId.clear();
    super.dispose();
  }

  void _initSelectedGroup() {
    final groups = <String>[];
    for (final f in widget.categoryFields) {
      final g = f.groupName.trim();
      if (g.isEmpty) continue;
      if (widget.hideReelTypeGroup && _isReelTypeGroupName(g)) continue;
      if (!groups.any((e) => e.toLowerCase() == g.toLowerCase())) {
        groups.add(g);
      }
    }
    if (groups.isNotEmpty) {
      _selectedGroup = groups.first;
    } else {
      _selectedGroup = null;
    }
    widget.selectedGroupListenable?.value = _selectedGroup;
  }

  Future<void> _loadStates() async {
    setState(() => _loadingStates = true);
    final uid = context.read<AuthProvider>().user?.id ?? '';
    final list = await ApiService.getStates(uid);
    if (!mounted) return;
    setState(() {
      _states = list;
      _loadingStates = false;
    });
    await _refreshAreaGeoBias();
  }

  Future<void> _onStatePicked(CategoryFieldModel f, String? stateName) async {
    widget.onDropdownChanged(f.fieldId, stateName);
    _clearAreaFieldTexts();
    await _refreshAreaGeoBias();
  }

  void _clearAreaFieldTexts() {
    for (final f in widget.categoryFields) {
      if (!_useGooglePlacesAreaWidget(f) && !_isAreaCategoryField(f)) continue;
      final c = widget.customFieldControllers[f.fieldId];
      if (c == null) continue;
      if (c.text.trim().isNotEmpty) c.clear();
    }
  }

  String _selectedStateNameFromForm() {
    for (final cf in widget.categoryFields.where(_isStateField)) {
      final v = (widget.dropdownSelections[cf.fieldId] ?? '').trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  Future<void> _refreshAreaGeoBias() async {
    final stateName = _selectedStateNameFromForm();
    if (stateName.isEmpty) {
      if (mounted) {
        setState(() {
          _areaBias = null;
          _areaGeoLoading = false;
        });
      }
      return;
    }
    if (mounted) setState(() => _areaGeoLoading = true);
    final bias = await geocodeAreaSearchBias(
      city: '',
      state: stateName,
    );
    if (!mounted) return;
    setState(() {
      _areaBias = bias;
      _areaGeoLoading = false;
    });
  }

  /// State dropdown column.
  Widget _buildStateInputColumn(CategoryFieldModel f) {
    final label = _labelForUi(f);
    // Show the saved state as the exact list entry (case and spaces may
    // differ, or an older listing may hold the state id): a value that is not
    // one of the items leaves the dropdown blank.
    final saved = (widget.dropdownSelections[f.fieldId] ?? '').trim();
    String? current;
    if (saved.isNotEmpty) {
      for (final s in _states) {
        if (s.stateName.trim().toLowerCase() == saved.toLowerCase() ||
            s.id.trim() == saved) {
          current = s.stateName;
          break;
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w600,
            color: context.themeMutedFg,
          ),
        ),
        SizedBox(height: 6.h),
        if (_loadingStates)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 10.h),
            child: Center(
              child: SizedBox(
                width: 22.w,
                height: 22.w,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              ),
            ),
          )
        else
          DropdownButtonFormField<String>(
            key: ValueKey<String>('state_dd_${f.fieldId}'),
            value: current,
            // ignore: deprecated_member_use
            isExpanded: true,
            hint: Text(
              label,
              style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: context.themeSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
                borderSide: BorderSide(color: context.themeOutline, width: 2),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
                borderSide: BorderSide(color: context.themeOutline, width: 2),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 2,
                ),
              ),
            ),
            items: _states
                .map(
                  (s) => DropdownMenuItem<String>(
                    value: s.stateName,
                    child: Text(
                      s.stateName,
                      style: TextStyle(fontSize: 14.sp, color: context.themeFg),
                    ),
                  ),
                )
                .toList(growable: false),
            onChanged: (v) => _onStatePicked(f, v),
          ),
      ],
    );
  }

  String _fmtDate(DateTime d) {
    String two(int n) => n < 10 ? '0$n' : '$n';
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  Future<void> _pickDateInto(TextEditingController c) async {
    final now = DateTime.now();
    DateTime initial = now;
    final raw = c.text.trim();
    // Try parse yyyy-mm-dd
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
    if (m != null) {
      final y = int.tryParse(m.group(1)!);
      final mo = int.tryParse(m.group(2)!);
      final da = int.tryParse(m.group(3)!);
      if (y != null && mo != null && da != null) {
        initial = DateTime(y, mo, da);
      }
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900, 1, 1),
      lastDate: DateTime(now.year + 20, 12, 31),
    );
    if (!mounted || picked == null) return;
    setState(() {
      c.text = _fmtDate(picked);
    });
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String>[];
    for (final f in widget.categoryFields) {
      final g = f.groupName.trim();
      if (g.isEmpty) continue;
      if (widget.hideReelTypeGroup && _isReelTypeGroupName(g)) continue;
      if (!groups.any((e) => e.toLowerCase() == g.toLowerCase())) {
        groups.add(g);
      }
    }
    // Manual flow: only the first group is shown; tab picker is hidden.
    final visibleGroups =
        widget.showOnlyFirstGroup && groups.isNotEmpty ? [groups.first] : groups;
    if (visibleGroups.isNotEmpty && _selectedGroup == null) {
      // Defensive: in case fields arrive after initState.
      _selectedGroup = visibleGroups.first;
      widget.selectedGroupListenable?.value = _selectedGroup;
    }

    Widget groupHeader(String group) {
      return Padding(
        padding: EdgeInsets.only(top: 6.h, bottom: 8.h),
        child: Text(
          group,
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
            color: context.themeFg,
          ),
        ),
      );
    }

    Widget groupPicker() {
      if (visibleGroups.length <= 1) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.only(bottom: 14.h),
        child: Wrap(
          spacing: 8.w,
          runSpacing: 8.h,
          children: [
            for (final g in visibleGroups)
              ChoiceChip(
                label: Text(
                  g,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color:
                        (_selectedGroup ?? '').toLowerCase() == g.toLowerCase()
                        ? AppColors.primaryForeground
                        : context.themeFg,
                  ),
                ),
                selected:
                    (_selectedGroup ?? '').toLowerCase() == g.toLowerCase(),
                onSelected: (_) => setState(() {
                  _selectedGroup = g;
                  widget.selectedGroupListenable?.value = _selectedGroup;
                }),
                selectedColor: AppColors.primary,
                backgroundColor: context.themeSurface,
                shape: StadiumBorder(
                  side: BorderSide(color: context.themeOutline),
                ),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      );
    }

    Widget renderField(CategoryFieldModel f) {
      final label = _labelForUi(f);
      final baseLabel = _labelFor(f);
      if (_isStateField(f)) {
        return Padding(
          padding: EdgeInsets.only(bottom: 12.h),
          child: _buildStateInputColumn(f),
        );
      }

      if (f.useDropdown && !_isAreaField(f)) {
        final current = widget.dropdownSelections[f.fieldId];
        return Padding(
          padding: EdgeInsets.only(bottom: 12.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: context.themeMutedFg,
                ),
              ),
              SizedBox(height: 6.h),
              DropdownButtonFormField<String>(
                key: ValueKey<String>('dd_${f.fieldId}'),
                value: current,
                // ignore: deprecated_member_use
                isExpanded: true,
                hint: Text(
                  baseLabel,
                  style: TextStyle(
                    fontSize: 14.sp,
                    color: context.themeMutedFg,
                  ),
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: context.themeSurface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16.r),
                    borderSide: BorderSide(
                      color: context.themeOutline,
                      width: 2,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16.r),
                    borderSide: BorderSide(
                      color: context.themeOutline,
                      width: 2,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16.r),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 2,
                    ),
                  ),
                ),
                items: f.fieldValues
                    .toSet()
                    .map(
                      (v) => DropdownMenuItem<String>(
                        value: v,
                        child: Text(
                          v,
                          style: TextStyle(
                            fontSize: 14.sp,
                            color: context.themeFg,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => widget.onDropdownChanged(f.fieldId, v),
              ),
            ],
          ),
        );
      }
      // if (f.useRadio) {
      //   final group = widget.radioSelections[f.fieldId];
      //   return Padding(
      //     padding: EdgeInsets.only(bottom: 12.h),
      //     child: Column(
      //       crossAxisAlignment: CrossAxisAlignment.start,
      //       children: [
      //         Text(
      //           label,
      //           style: TextStyle(
      //             fontSize: 12.sp,
      //             fontWeight: FontWeight.w600,
      //             color: context.themeMutedFg,
      //           ),
      //         ),
      //         SizedBox(height: 6.h),
      //         Wrap(
      //           spacing: 10.w,
      //           runSpacing: 10.h,
      //           children: f.fieldValues.map((opt) {
      //             final selected = (group ?? '') == opt;
      //             return ChoiceChip(
      //               label: Text(
      //                 opt,
      //                 style: TextStyle(
      //                   fontSize: 13.sp,
      //                   fontWeight: FontWeight.w600,
      //                   color: selected
      //                       ? AppColors.primaryForeground
      //                       : context.themeFg,
      //                 ),
      //               ),
      //               selected: selected,
      //               selectedColor: AppColors.primary,
      //               backgroundColor: context.themeSurface,
      //               side: BorderSide(
      //                 color: selected
      //                     ? AppColors.primary
      //                     : context.themeOutline,
      //                 width: 1.5,
      //               ),
      //               onSelected: (_) =>
      //                   widget.onRadioChanged(f.fieldId, opt),
      //             );
      //           }).toList(growable: false),
      //         ),
      //       ],
      //     ),
      //   );
      // }
      if (f.useRadio) {
        final group = widget.radioSelections[f.fieldId];

        return Padding(
          padding: EdgeInsets.only(bottom: 12.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: context.themeMutedFg,
                ),
              ),
              SizedBox(height: 6.h),

              Wrap(
                spacing: 12.w,
                runSpacing: 10.h,
                children: f.fieldValues.map((opt) {
                  final selected = group == opt;

                  return InkWell(
                    key: ValueKey<String>('rad_${f.fieldId}_${opt.hashCode}'),
                    onTap: () {
                      widget.onRadioChanged(f.fieldId, opt);
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 20.w,
                          height: 20.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? AppColors.primary
                                  : context.themeOutline,
                              width: 2,
                            ),
                          ),
                          child: selected
                              ? Center(
                                  child: Container(
                                    width: 10.w,
                                    height: 10.w,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                )
                              : null,
                        ),

                        SizedBox(width: 6.w),

                        Text(
                          opt,
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                            color: context.themeFg,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      }
      if (f.useCheckbox) {
        final selected = widget.checkboxSelections[f.fieldId] ?? <String>{};
        return Padding(
          padding: EdgeInsets.only(bottom: 12.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: context.themeMutedFg,
                ),
              ),
              SizedBox(height: 6.h),
              Wrap(
                spacing: 10.w,
                runSpacing: 10.h,
                children: f.fieldValues
                    .map((opt) {
                      final isOn = selected.contains(opt);
                      return FilterChip(
                        key: ValueKey<String>('fcb_${f.fieldId}_${opt.hashCode}'),
                        label: Text(
                          opt,
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                            color: isOn
                                ? AppColors.primaryForeground
                                : context.themeFg,
                          ),
                        ),
                        selected: isOn,
                        selectedColor: AppColors.primary,
                        backgroundColor: context.themeSurface,
                        checkmarkColor: AppColors.primaryForeground,
                        side: BorderSide(
                          color: isOn
                              ? AppColors.primary
                              : context.themeOutline,
                          width: 1.5,
                        ),
                        onSelected: (v) =>
                            widget.onCheckboxChanged(f.fieldId, opt, v),
                      );
                    })
                    .toList(growable: false),
              ),
            ],
          ),
        );
      }
      final c = widget.customFieldControllers[f.fieldId];
      if (c == null) return SizedBox(height: 0.h);
      return Padding(
        padding: EdgeInsets.only(bottom: 12.h),
        child: f.isDate
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: context.themeMutedFg,
                    ),
                  ),
                  SizedBox(height: 6.h),
                  TextField(
                    controller: c,
                    readOnly: true,
                    onTap: () => _pickDateInto(c),
                    style: TextStyle(fontSize: 14.sp, color: context.themeFg),
                    decoration: InputDecoration(
                      hintText: _labelFor(f),
                      filled: true,
                      fillColor: context.themeSurface,
                      suffixIcon: Icon(
                        Icons.calendar_month_rounded,
                        color: context.themeMutedFg,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: BorderSide(
                          color: context.themeOutline,
                          width: 2,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: BorderSide(
                          color: context.themeOutline,
                          width: 2,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        borderSide: const BorderSide(
                          color: AppColors.primary,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : (_useGooglePlacesAreaWidget(f))
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                          color: context.themeMutedFg,
                        ),
                      ),
                      SizedBox(height: 6.h),
                      Builder(
                        builder: (context) {
                          final stateName = _selectedStateNameFromForm();
                          final canSearchArea = stateName.isNotEmpty;
                          final deco = InputDecoration(
                            hintText: canSearchArea
                                ? label
                                : _createReelUiMessage(
                                    widget.formLanguage,
                                    'select_state_first',
                                  ),
                            filled: true,
                            fillColor: context.themeSurface, 
                            // border: OutlineInputBorder(
                            //   borderRadius: BorderRadius.circular(16.r),
                            //   borderSide: BorderSide(
                            //     color: context.themeOutline,
                            //     width: 2,
                            //   ),
                            // ),
                            // enabledBorder: OutlineInputBorder(
                            //   borderRadius: BorderRadius.circular(16.r),
                            //   borderSide: BorderSide(
                            //     color: context.themeOutline,
                            //     width: 2,
                            //   ),
                            // ),
                            // focusedBorder: OutlineInputBorder(
                            //   borderRadius: BorderRadius.circular(16.r),
                            //   borderSide: const BorderSide(
                            //     color: AppColors.primary,
                            //     width: 2,
                            //   ),
                            // ),
                             suffixIcon: IconButton(
                              tooltip: 'Clear',
                              onPressed: () {
                                c.clear();
                                FocusScope.of(context).unfocus();
                                setState(() {});
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18.sp,
                                color: context.themeMutedFg,
                              ),
                            ),
                          );
                          if (!canSearchArea) {
                            return TextField(
                              controller: c,
                              readOnly: true,
                              decoration: deco,
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              KeyedSubtree(
                                key: ValueKey<String>(
                                  'gplace_${f.fieldId}_$stateName',
                                ),
                                child: AreaPlacesAutocompleteField(
                                  controller: c,
                                  focusNode: _areaFocusFor(f.fieldId),
                                  decoration: deco,
                                  city: '',
                                  state: stateName,
                                  bias: _areaBias,
                                  minChars: 2,
                                  onRejected: () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          _createReelUiMessage(
                                            widget.formLanguage,
                                            'area_outside_city',
                                          ),
                                        ),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  },
                                  onSelected: (_) => setState(() {}),
                                ),
                              ),
                              if (_areaGeoLoading) ...[
                                SizedBox(height: 6.h),
                                SizedBox(
                                  width: 16.w,
                                  height: 16.w,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  )
                : _AiLabeledField(
                    label: label,
                    controller: c,
                    hint: _labelFor(f),
                    maxLines: f.isMultiline ? 4 : 1,
                  ),
      );
    }

    final children = <Widget>[];
    children.add(groupPicker());
    final selected = _selectedGroup?.trim() ?? '';
    // In manual flow (showOnlyFirstGroup), restrict visible fields to the
    // first group only so the user sees only the Basic tab fields.
    final firstGroup =
        widget.showOnlyFirstGroup && visibleGroups.isNotEmpty
            ? visibleGroups.first.toLowerCase()
            : '';
    final fields = selected.isEmpty
        ? widget.categoryFields
              .where((f) {
                if (widget.hideReelTypeGroup &&
                    _isReelTypeGroupName(f.groupName)) return false;
                if (firstGroup.isNotEmpty) {
                  final g = f.groupName.trim().toLowerCase();
                  return g.isEmpty || g == firstGroup;
                }
                return true;
              })
            .toList(growable: false)
        : widget.categoryFields
            .where((f) {
              final g = f.groupName.trim();
              if (widget.hideReelTypeGroup && _isReelTypeGroupName(g)) {
                return false;
              }
              if (firstGroup.isNotEmpty &&
                  g.toLowerCase() != firstGroup &&
                  g.isNotEmpty) {
                return false;
              }
              // Show ungrouped fields in every group.
              return g.isEmpty || g.toLowerCase() == selected.toLowerCase();
            })
            .toList(growable: false);

    String lastGroup = '';
    for (var i = 0; i < fields.length; i++) {
      final f = fields[i];
      final g = f.groupName.trim();
      if (widget.hideReelTypeGroup && _isReelTypeGroupName(g)) {
        // Defensive: never show Reel type group header in recreate.
        continue;
      }
      if (g.isNotEmpty && g.toLowerCase() != lastGroup.toLowerCase()) {
        lastGroup = g;
        children.add(groupHeader(g));
      }
      children.add(
        KeyedSubtree(
          key: ValueKey<String>(
            'cf_${f.fieldId}_${f.groupName}_${f.ordering}_${f.fieldLabel.hashCode}',
          ),
          child: renderField(f),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _ManualDynamicDetailsStep extends StatelessWidget {
  const _ManualDynamicDetailsStep({
    required this.selectedCategoryName,
    required this.formLanguage,
    required this.categoryFields,
    required this.customFieldControllers,
    required this.dropdownSelections,
    required this.radioSelections,
    required this.checkboxSelections,
    required this.selectedGroupListenable,
    this.hideReelTypeGroup = false,
    this.nextLabel = 'Next',
    this.nextLoading = false,
    required this.onDropdownChanged,
    required this.onRadioChanged,
    required this.onCheckboxChanged,
    required this.onNext,
  });

  /// Category picked in the previous step (shown as screen title).
  final String selectedCategoryName;
  final String formLanguage;
  final List<CategoryFieldModel> categoryFields;
  final Map<String, TextEditingController> customFieldControllers;
  final Map<String, String?> dropdownSelections;
  final Map<String, String?> radioSelections;
  final Map<String, Set<String>> checkboxSelections;
  final ValueNotifier<String?> selectedGroupListenable;
  final bool hideReelTypeGroup;
  final String nextLabel;
  final bool nextLoading;
  final void Function(String fieldId, String? value) onDropdownChanged;
  final void Function(String fieldId, String? value) onRadioChanged;
  final void Function(String fieldId, String option, bool selected)
  onCheckboxChanged;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final groups = <String>[];
    for (final f in categoryFields) {
      final g = f.groupName.trim();
      if (g.isEmpty) continue;
      if (hideReelTypeGroup &&
          (g.toLowerCase().contains('reel type') ||
              g.toLowerCase().contains('reel_type')))
        continue;
      if (!groups.any((e) => e.toLowerCase() == g.toLowerCase())) groups.add(g);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          selectedCategoryName.trim().isNotEmpty
              ? selectedCategoryName.trim()
              : 'Listing details',
          style: GoogleFonts.outfit(
            fontSize: 24.sp,
            fontWeight: FontWeight.w700,
            color: context.themeFg,
          ),
        ),
        SizedBox(height: 8.h),
        Text(
          'Answer the questions below for this category.',
          style: TextStyle(fontSize: 12.sp, color: context.themeMutedFg),
        ),
        SizedBox(height: 16.h),
        _CategoryDynamicFieldsList(
          categoryFields: categoryFields,
          customFieldControllers: customFieldControllers,
          dropdownSelections: dropdownSelections,
          radioSelections: radioSelections,
          checkboxSelections: checkboxSelections,
          formLanguage: formLanguage,
          onDropdownChanged: onDropdownChanged,
          onRadioChanged: onRadioChanged,
          onCheckboxChanged: onCheckboxChanged,
          selectedGroupListenable: selectedGroupListenable,
          hideReelTypeGroup: hideReelTypeGroup,
          showOnlyFirstGroup: true,
        ),
        SizedBox(height: 24.h),
        ValueListenableBuilder<String?>(
          valueListenable: selectedGroupListenable,
          builder: (context, selectedGroup, _) {
            // Manual flow always shows only the first group, so the button
            // always shows the final label (Next / Save).
            final label = nextLoading ? 'Saving…' : nextLabel;
            return GradientButton(
              label: label,
              onPressed: nextLoading ? () {} : onNext,
            );
          },
        ),
        SizedBox(height: 32.h),
      ],
    );
  }
}

class _AiProgressKeys {
  static const String script = 'script_generation';
  static const String audio = 'audio_generation';
  static const String compressing = 'compressing';
  static const String mergingAudio = 'merging_audio';
  static const String preparingFinalVideo = 'preparing_final_video';
  static const String prepareVideo = 'prepare_video_step';
}

class _AiProgressStage {
  const _AiProgressStage({
    required this.key,
    required this.title,
    required this.helperText,
    required this.tickEvery,
  });

  final String key;
  final String title;
  final String helperText;
  final Duration tickEvery;
}

class _AiProgressState {
  const _AiProgressState({
    required this.stageKey,
    required this.stageTitle,
    required this.helperText,
    required this.progress,
  });

  final String stageKey;
  final String stageTitle;
  final String helperText;
  final int progress;
}

class _AiProgressView extends StatelessWidget {
  const _AiProgressView({
    required this.listenable,
    required this.visibleStageKeys,
  });

  final ValueListenable<_AiProgressState?> listenable;
  final Set<String> visibleStageKeys;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<_AiProgressState?>(
      valueListenable: listenable,
      builder: (context, progress, _) {
        if (progress == null || !visibleStageKeys.contains(progress.stageKey)) {
          return const SizedBox.shrink();
        }
        final value = (progress.progress.clamp(0, 100)) / 100.0;
        return Container(
          padding: EdgeInsets.all(14.w),
          decoration: BoxDecoration(
            color: context.themeSurface,
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: context.themeOutline),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 52.w,
                height: 52.w,
                child: Stack(
                  fit: StackFit.expand,
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: value,
                      strokeWidth: 5,
                      backgroundColor: context.themeOutline.withValues(
                        alpha: 0.35,
                      ),
                      color: AppColors.primary,
                    ),
                    Center(
                      child: Text(
                        '${progress.progress}%',
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: context.themeFg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      progress.stageTitle,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: context.themeFg,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      progress.helperText,
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: context.themeMutedFg,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AiEventDetailsStep extends StatelessWidget {
  const _AiEventDetailsStep({
    required this.selectedCategoryName,
    required this.categoryFields,
    required this.customFieldControllers,
    required this.dropdownSelections,
    required this.radioSelections,
    required this.checkboxSelections,
    required this.selectedGroupListenable,
    required this.scriptLanguageLabel,
    required this.voiceGender,
    required this.voiceSpeaker,
    required this.loading,
    required this.progressListenable,
    required this.onVoiceChanged,
    required this.onVoiceSpeakerChanged,
    required this.onDropdownChanged,
    required this.onRadioChanged,
    required this.onCheckboxChanged,
    required this.onSubmit,
    this.hideReelTypeGroup = false,
  });

  /// Category picked in the previous step (shown as screen title).
  final String selectedCategoryName;
  final List<CategoryFieldModel> categoryFields;
  final Map<String, TextEditingController> customFieldControllers;
  final Map<String, String?> dropdownSelections;
  final Map<String, String?> radioSelections;
  final Map<String, Set<String>> checkboxSelections;
  final ValueNotifier<String?> selectedGroupListenable;

  /// Hindi | English | Gujarati — from template language picker (not editable here).
  final String scriptLanguageLabel;
  final String voiceGender;
  final String voiceSpeaker;
  final bool loading;
  final ValueListenable<_AiProgressState?> progressListenable;
  final ValueChanged<String> onVoiceChanged;
  final ValueChanged<String> onVoiceSpeakerChanged;
  final void Function(String fieldId, String? value) onDropdownChanged;
  final void Function(String fieldId, String? value) onRadioChanged;
  final void Function(String fieldId, String option, bool selected)
  onCheckboxChanged;
  final VoidCallback onSubmit;
  final bool hideReelTypeGroup;

  @override
  Widget build(BuildContext context) {
    final groups = <String>[];
    for (final f in categoryFields) {
      final g = f.groupName.trim();
      if (g.isEmpty) continue;
      if (hideReelTypeGroup &&
          (g.toLowerCase().contains('reel type') ||
              g.toLowerCase().contains('reel_type')))
        continue;
      if (!groups.any((e) => e.toLowerCase() == g.toLowerCase())) groups.add(g);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          selectedCategoryName.trim().isNotEmpty
              ? selectedCategoryName.trim()
              : 'Listing details',
          style: GoogleFonts.outfit(
            fontSize: 24.sp,
            fontWeight: FontWeight.w700,
            color: context.themeFg,
          ),
        ),
        SizedBox(height: 4.h),
        _CategoryDynamicFieldsList(
          categoryFields: categoryFields,
          customFieldControllers: customFieldControllers,
          dropdownSelections: dropdownSelections,
          radioSelections: radioSelections,
          checkboxSelections: checkboxSelections,
          formLanguage: scriptLanguageLabel,
          onDropdownChanged: onDropdownChanged,
          onRadioChanged: onRadioChanged,
          onCheckboxChanged: onCheckboxChanged,
          selectedGroupListenable: selectedGroupListenable,
          hideReelTypeGroup: hideReelTypeGroup,
        ),
        ValueListenableBuilder<String?>(
          valueListenable: selectedGroupListenable,
          builder: (context, selectedGroup, _) {
            final sel = (selectedGroup ?? '').trim();
            final hasGroups = groups.isNotEmpty;
            final isLast =
                !hasGroups ||
                (sel.isNotEmpty &&
                    sel.toLowerCase() == groups.last.toLowerCase());
            if (!isLast) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 20.h),
                  GradientButton(
                    label: loading ? 'Please wait…' : 'Next',
                    onPressed: loading ? () {} : onSubmit,
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 16.h),
                Text(
                  'Reel voice (Male / Female)',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                    color: context.themeMutedFg,
                  ),
                ),
                SizedBox(height: 8.h),
                Row(
                  children: [
                    Expanded(
                      child: _AiVoiceChip(
                        label: 'Male',
                        selected: voiceGender == 'male',
                        onTap: () => onVoiceChanged('male'),
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: _AiVoiceChip(
                        label: 'Female',
                        selected: voiceGender == 'female',
                        onTap: () => onVoiceChanged('female'),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 12.h),
                Text(
                  'Voice',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                    color: context.themeMutedFg,
                  ),
                ),
                SizedBox(height: 6.h),
                DropdownButtonFormField<String>(
                  value: voiceSpeaker,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: context.themeSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14.w,
                      vertical: 12.h,
                    ),
                  ),
                  items: (voiceGender == 'male'
                          ? SarvamConstants.maleVoices
                          : SarvamConstants.femaleVoices)
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) onVoiceSpeakerChanged(v);
                  },
                ),
                SizedBox(height: 24.h),
                GradientButton(
                  label: loading ? 'Please wait…' : 'Continue to video',
                  onPressed: loading ? () {} : onSubmit,
                ),
              ],
            );
          },
        ),
        SizedBox(height: 32.h),
      ],
    );
  }
}

class _AiLabeledField extends StatelessWidget {
  const _AiLabeledField({
    required this.label,
    required this.controller,
    required this.hint,
    this.maxLines = 1,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w600,
            color: context.themeMutedFg,
          ),
        ),
        SizedBox(height: 6.h),
        TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: context.themeSurface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16.r),
              borderSide: BorderSide(color: context.themeOutline, width: 2),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16.r),
              borderSide: BorderSide(color: context.themeOutline, width: 2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16.r),
              borderSide: const BorderSide(color: AppColors.primary, width: 2),
            ),
          ),
          style: TextStyle(fontSize: 14.sp, color: context.themeFg),
        ),
      ],
    );
  }
}

class _AiVoiceChip extends StatelessWidget {
  const _AiVoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16.r),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 14.h),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [AppColors.primary, AppColors.primary],
                  )
                : null,
            color: selected ? null : context.themeSurface,
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: selected ? AppColors.primary : context.themeOutline,
              width: 2,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.primaryForeground : context.themeFg,
            ),
          ),
        ),
      ),
    );
  }
}

class _AiScriptStep extends StatefulWidget {
  const _AiScriptStep({
    required this.scriptController,
    required this.reelLanguage,
    required this.voiceGender,
    required this.scriptLoading,
    required this.ttsLoading,
    required this.progressListenable,
    required this.onAutoGenerateScript,
    required this.onGenerateAudio,
  });

  final TextEditingController scriptController;
  final String reelLanguage;
  final String voiceGender;
  final bool scriptLoading;
  final bool ttsLoading;
  final ValueListenable<_AiProgressState?> progressListenable;
  final Future<void> Function() onAutoGenerateScript;
  final VoidCallback onGenerateAudio;

  @override
  State<_AiScriptStep> createState() => _AiScriptStepState();
}

class _AiScriptStepState extends State<_AiScriptStep> {
  bool _triggered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _triggerOnce());
  }

  void _triggerOnce() {
    if (!mounted || _triggered) return;
    if (widget.scriptController.text.isNotEmpty) return;
    if (widget.scriptLoading) return;
    _triggered = true;
    widget.onAutoGenerateScript();
  }

  @override
  Widget build(BuildContext context) {
    final loading = widget.scriptLoading || widget.ttsLoading;
    final scriptReady = !widget.scriptLoading && widget.scriptController.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Your script',
          style: GoogleFonts.outfit(
            fontSize: 24.sp,
            fontWeight: FontWeight.w700,
            color: context.themeFg,
          ),
        ),
        SizedBox(height: 8.h),
        Text(
          'Edit if needed. Voice will use ${widget.reelLanguage} + ${widget.voiceGender == 'male' ? 'male' : 'female'} (from your previous choices).',
          style: TextStyle(fontSize: 12.sp, color: context.themeMutedFg),
        ),
        SizedBox(height: 16.h),
        _AiProgressView(
          listenable: widget.progressListenable,
          visibleStageKeys: const {_AiProgressKeys.script},
        ),
        if (widget.scriptLoading) ...[
          SizedBox(height: 12.h),
          Center(
            child: Text(
              'Generating script…',
              style: TextStyle(fontSize: 13.sp, color: context.themeMutedFg),
            ),
          ),
          SizedBox(height: 16.h),
        ],
        if (scriptReady) ...[
          TextField(
            controller: widget.scriptController,
            maxLines: 12,
            decoration: InputDecoration(
              hintText: 'Your reel script…',
              filled: true,
              fillColor: context.themeSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.r),
              ),
            ),
            style: TextStyle(
              fontSize: 14.sp,
              color: context.themeFg,
              height: 1.4,
            ),
          ),
          SizedBox(height: 20.h),
          _AiProgressView(
            listenable: widget.progressListenable,
            visibleStageKeys: const {_AiProgressKeys.audio},
          ),
          SizedBox(height: widget.ttsLoading ? 12.h : 0),
          GradientButton(
            label: widget.ttsLoading ? 'Generating audio…' : 'Generate audio',
            onPressed: widget.ttsLoading ? () {} : widget.onGenerateAudio,
          ),
          SizedBox(height: 32.h),
        ],
      ],
    );
  }
}

class _AiAudioPreviewStep extends StatefulWidget {
  const _AiAudioPreviewStep({required this.audioPath, required this.onNext});

  final String audioPath;
  final VoidCallback onNext;

  @override
  State<_AiAudioPreviewStep> createState() => _AiAudioPreviewStepState();
}

class _AiAudioPreviewStepState extends State<_AiAudioPreviewStep> {
  late final AudioPlayer _player = AudioPlayer();
  bool _playing = false;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      setState(() => _playing = false);
    } else {
      await _player.play(DeviceFileSource(widget.audioPath));
      setState(() => _playing = true);
    }
  }

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Voice preview',
          style: GoogleFonts.outfit(
            fontSize: 24.sp,
            fontWeight: FontWeight.w700,
            color: context.themeFg,
          ),
        ),
        SizedBox(height: 16.h),
        Center(
          child: IconButton.filled(
            style: IconButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.primaryForeground,
            ),
            iconSize: 48.sp,
            onPressed: _toggle,
            icon: Icon(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
        ),
        SizedBox(height: 8.h),
        Center(
          child: Text(
            _playing ? 'Playing…' : 'Tap to play / pause',
            style: TextStyle(fontSize: 13.sp, color: context.themeMutedFg),
          ),
        ),
        SizedBox(height: 24.h),
        GradientButton(label: 'Next', onPressed: widget.onNext),
        SizedBox(height: 32.h),
      ],
    );
  }
}

/// Auto-combines video + voiceover, then offers upload (same API as manual reel).
class _AiFinalizeReelStep extends StatefulWidget {
  const _AiFinalizeReelStep({
    required this.videoFile,
    required this.audioPath,
    required this.mergedVideoPath,
    required this.mergeBusy,
    required this.mergeFailed,
    required this.uploadBusy,
    required this.progressListenable,
    required this.onAutoMerge,
    required this.onRetryMerge,
    required this.onUpload,
    required this.onCancel,
    this.reelTitle,
  });

  final XFile? videoFile;
  final String? audioPath;
  final String? mergedVideoPath;
  final bool mergeBusy;
  final bool mergeFailed;
  final bool uploadBusy;
  final ValueListenable<_AiProgressState?> progressListenable;
  final Future<void> Function() onAutoMerge;
  final Future<void> Function() onRetryMerge;
  final Future<void> Function() onUpload;
  final VoidCallback onCancel;
  final String? reelTitle;

  @override
  State<_AiFinalizeReelStep> createState() => _AiFinalizeReelStepState();
}

class _AiFinalizeReelStepState extends State<_AiFinalizeReelStep> {
  bool _scheduledAutoMerge = false;
  bool _downloadBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scheduleAutoMergeOnce(),
    );
  }

  @override
  void didUpdateWidget(covariant _AiFinalizeReelStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    final videoChanged = widget.videoFile?.path != oldWidget.videoFile?.path;
    final mergedCleared =
        widget.mergedVideoPath == null && oldWidget.mergedVideoPath != null;
    if (mergedCleared || videoChanged) {
      _scheduledAutoMerge = false;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scheduleAutoMergeOnce(),
      );
    }
  }

  void _scheduleAutoMergeOnce() {
    if (!mounted) return;
    if (_scheduledAutoMerge) return;
    if (kIsWeb) return;
    if (widget.mergedVideoPath != null) return;
    if (widget.videoFile == null ||
        widget.audioPath == null ||
        widget.audioPath!.isEmpty)
      return;
    if (widget.mergeBusy) return;
    _scheduledAutoMerge = true;
    widget.onAutoMerge();
  }

  Future<void> _onDownloadMerged() async {
    if (_downloadBusy || kIsWeb) return;
    final path = widget.mergedVideoPath?.trim() ?? '';
    if (path.isEmpty) return;
    setState(() => _downloadBusy = true);
    try {
      bool noWatermark = false;
      try {
        final sub = context.read<SubscriptionsProvider>().current;
        noWatermark = sub?.plan?.reelDuration == 90;
      } catch (_) {}
      await exportWatermarkedVideoToGallery(
        context: context,
        inputVideoPath: path,
        reelId: 'create_reel_ai',
        skipWatermark: noWatermark,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Download complete'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save video: $e'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Theme.of(context).colorScheme.errorContainer,
        ),
      );
    } finally {
      if (mounted) setState(() => _downloadBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasVideo = widget.videoFile != null;
    final hasAudio = widget.audioPath != null && widget.audioPath!.isNotEmpty;
    final canMergeOnDevice = hasVideo && hasAudio && !kIsWeb;
    final merged =
        widget.mergedVideoPath != null && widget.mergedVideoPath!.isNotEmpty;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final safeWidth = screenWidth.isFinite && screenWidth > 0
        ? screenWidth
        : 400.0;
    final previewHeight = safeWidth * 14 / 9;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Almost done',
          style: GoogleFonts.outfit(
            fontSize: 24.sp,
            fontWeight: FontWeight.w700,
            color: context.themeFg,
          ),
        ),
        SizedBox(height: 20.h),
        if (merged) ...[
          Text(
            'Preview',
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w600,
              color: context.themeMutedFg,
            ),
          ),
          SizedBox(height: 8.h),
          SizedBox(
            height: previewHeight.clamp(180.0, 420.0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12.r),
              child: Stack(
                children: [
                  _PreviewVideoPlayer(
                    key: ValueKey<String>(widget.mergedVideoPath!),
                    videoPath: widget.mergedVideoPath!,
                    overlayText: 'Preview',
                  ),
                  if (widget.reelTitle != null &&
                      widget.reelTitle!.trim().isNotEmpty)
                    Positioned(
                      // 192 / 1920 = ratio matching the FFmpeg overlay position.
                      top: previewHeight.clamp(180.0, 420.0) * (192 / 1920),
                      left: 0,
                      right: 0,
                      child: Container(
                        color: const Color(0x80FFFFFF),
                        padding: EdgeInsets.symmetric(
                          vertical: 6.h,
                          horizontal: 8.w,
                        ),
                        child: Text(
                          widget.reelTitle!.trim(),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.black,
                            height: 1.18,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: 20.h),
          GradientButton(
            label: widget.uploadBusy ? 'Publishing…' : 'Upload reel',
            onPressed: widget.uploadBusy
                ? () {}
                : () {
                    widget.onUpload();
                  },
          ),
        ] else if (!canMergeOnDevice) ...[
          Container(
            padding: EdgeInsets.all(14.w),
            decoration: BoxDecoration(
              color: context.themeSurface,
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(color: context.themeOutline),
            ),
            child: Text(
              kIsWeb
                  ? 'Open the app on Android, iOS, or macOS to combine your video with the voiceover and publish.'
                  : 'Add a video and complete the voice step to continue.',
              style: TextStyle(
                fontSize: 12.sp,
                color: context.themeMutedFg,
                height: 1.45,
              ),
            ),
          ),
        ] else if (widget.mergeFailed && !widget.mergeBusy) ...[
          Text(
            'We couldn’t combine video and audio. Check storage space and try again.',
            style: TextStyle(
              fontSize: 13.sp,
              color: context.themeMutedFg,
              height: 1.4,
            ),
          ),
          SizedBox(height: 16.h),
          GradientButton(
            label: 'Try again',
            onPressed: widget.uploadBusy
                ? () {}
                : () {
                    widget.onRetryMerge();
                  },
          ),
        ] else ...[
          SizedBox(height: 24.h),
          _AiProgressView(
            listenable: widget.progressListenable,
            visibleStageKeys: const {
              _AiProgressKeys.compressing,
              _AiProgressKeys.mergingAudio,
              _AiProgressKeys.preparingFinalVideo,
            },
          ),
        ],
        SizedBox(height: 16.h),
        OutlinedButton(
          onPressed: widget.uploadBusy || widget.mergeBusy
              ? () {}
              : widget.onCancel,
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.symmetric(vertical: 14.h),
            side: BorderSide(color: context.themeOutline, width: 2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16.r),
            ),
          ),
          child: Text(
            'Cancel',
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w700,
              color: context.themeFg,
            ),
          ),
        ),
        SizedBox(height: 32.h),
      ],
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({
    required this.icon,
    required this.title,
    required this.desc,
    required this.subtitle,
    required this.isGradient,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String desc;
  final String subtitle;
  final bool isGradient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.themeSurface,
      borderRadius: BorderRadius.circular(24.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24.r),
        child: Container(
          padding: EdgeInsets.all(24.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24.r),
            border: Border.all(color: context.themeOutline, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56.w,
                height: 56.w,
                decoration: BoxDecoration(
                  gradient: isGradient
                      ? const LinearGradient(
                          colors: [AppColors.primary, AppColors.primary],
                        )
                      : null,
                  color: isGradient
                      ? null
                      : AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16.r),
                ),
                child: Icon(
                  icon,
                  size: 28.sp,
                  color: isGradient
                      ? AppColors.primaryForeground
                      : AppColors.primary,
                ),
              ),
              SizedBox(height: 16.h),
              Text(
                title,
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w700,
                  color: context.themeFg,
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                desc,
                style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
              ),
              SizedBox(height: 12.h),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryStep extends StatelessWidget {
  const _CategoryStep({
    required this.categories,
    required this.category,
    required this.onSelect,
    required this.onNext,
    this.nextLoading = false,
  });

  final List<CategoryModel> categories;
  final String category;
  final ValueChanged<String> onSelect;
  final VoidCallback onNext;
  final bool nextLoading;

  @override
  Widget build(BuildContext context) {
    final list = categories
        .map((c) => c.categoryName)
        .where((s) => s.isNotEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Select Category',
          style: GoogleFonts.outfit(
            fontSize: 24.sp,
            fontWeight: FontWeight.w700,
            color: context.themeFg,
          ),
        ),
        SizedBox(height: 16.h),
        if (list.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 24.h),
            child: Center(
              child: Text(
                'Loading categories...',
                style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
              ),
            ),
          )
        else
          ...List.generate(
            list.length,
            (i) => Padding(
              padding: EdgeInsets.only(bottom: 12.h),
              child: Material(
                color: category == list[i]
                    ? AppColors.primary.withValues(alpha: 0.1)
                    : context.themeSurface,
                borderRadius: BorderRadius.circular(16.r),
                child: InkWell(
                  onTap: () => onSelect(list[i]),
                  borderRadius: BorderRadius.circular(16.r),
                  child: Container(
                    padding: EdgeInsets.all(16.w),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16.r),
                      border: Border.all(
                        color: category == list[i]
                            ? AppColors.primary
                            : context.themeOutline,
                        width: 2,
                      ),
                    ),
                    child: Text(
                      list[i],
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w600,
                        color: context.themeFg,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        SizedBox(height: 24.h),
        GradientButton(
          label: nextLoading ? 'Loading…' : 'Next',
          onPressed: (category.isNotEmpty && !nextLoading) ? onNext : () {},
        ),
        SizedBox(height: 32.h),
      ],
    );
  }
}

// Static manual step (_DetailsStep / _DetailField: Title, Description, Price, Location) removed.
// Manual upload now uses `_ManualDynamicDetailsStep` + `/get-category-fields` like the AI flow.

/// Android gallery often returns a `content://` URI; [File] and [VideoPlayerController.file]
/// need a real path. Copy into temp when needed. **Camera** on some OEMs returns a path that
/// is still being finalized — copying to app temp improves duration probe reliability.
Future<XFile> _materializePickedVideoIfNeeded(
  XFile file, {
  required ImageSource source,
}) async {
  if (kIsWeb) return file;
  final p = file.path;
  final androidCamera =
      !kIsWeb && Platform.isAndroid && source == ImageSource.camera;
  final needsCopy =
      androidCamera ||
      p.startsWith('content://') ||
      p.isEmpty ||
      !await File(p).exists();
  if (!needsCopy) return file;

  final dir = await getTemporaryDirectory();
  var safeName = file.name.replaceAll(RegExp(r'[/\\?%*:|"<>]'), '_');
  if (safeName.isEmpty || !safeName.contains('.')) {
    safeName = 'picked_${DateTime.now().millisecondsSinceEpoch}.mp4';
  } else {
    final dot = safeName.lastIndexOf('.');
    final base = safeName.substring(0, dot);
    final ext = safeName.substring(dot);
    safeName = '${base}_${DateTime.now().millisecondsSinceEpoch}$ext';
  }
  final outPath = '${dir.path}/$safeName';
  await file.saveTo(outPath);
  return XFile(outPath, name: safeName, mimeType: file.mimeType);
}

/// Reads duration with retries (camera files are sometimes not ready immediately).
Future<Duration?> _probeVideoDuration(String path) async {
  if (kIsWeb) return null;
  for (var attempt = 0; attempt < 4; attempt++) {
    if (attempt > 0) {
      await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
    }
    VideoPlayerController? ctrl;
    try {
      if (Platform.isAndroid && path.startsWith('content://')) {
        ctrl = VideoPlayerController.contentUri(Uri.parse(path));
      } else {
        ctrl = VideoPlayerController.file(File(path));
      }
      await ctrl.initialize().timeout(const Duration(seconds: 30));
      final d = ctrl.value.duration;
      await ctrl.dispose();
      ctrl = null;
      if (d > Duration.zero) return d;
    } catch (e) {
      await ctrl?.dispose();
      debugPrint(
        '[CreateReel] duration probe attempt ${attempt + 1} failed: $e',
      );
    }
  }
  return null;
}

class _UploadStep extends StatelessWidget {
  const _UploadStep({
    required this.isAi,
    required this.onNext,
    this.selectedVideo,
    this.onVideoSelected,
    this.selectedVideoSec = 0,
    this.aiTotalDurationSec = 60,
    this.onDurationChanged,
    this.aiGridVideos,
    this.aiGridSecs,
    this.aiBusy = false,
    this.progressListenable,
    this.onAiGridVideoSelected,
    this.onAiGridSlotClear,
    this.selectedHookVideoUrl,
    this.onHookVideoTap,
  });

  static final ImagePicker _imagePicker = ImagePicker();
  static bool _pickerInFlight = false;
  static bool _pickerScheduled = false;

  final bool isAi;
  final Future<void> Function() onNext;
  final XFile? selectedVideo;
  final ValueChanged<XFile?>? onVideoSelected;
  final int selectedVideoSec;
  final int aiTotalDurationSec;
  final ValueChanged<int>? onDurationChanged;
  final List<XFile?>? aiGridVideos;
  final List<int>? aiGridSecs;
  final bool aiBusy;
  final ValueListenable<_AiProgressState?>? progressListenable;
  final void Function(int slotIndex, XFile? file)? onAiGridVideoSelected;
  final void Function(int slotIndex)? onAiGridSlotClear;
  final String? selectedHookVideoUrl;
  final VoidCallback? onHookVideoTap;

  /// Opening the picker in the same frame as [Navigator.pop] (bottom sheet) often
  /// cancels the camera intent on Android. Defer until the route has settled.
  void _schedulePickVideo(
    BuildContext context,
    ImageSource source,
    ValueChanged<XFile?>? callback,
  ) {
    if (_pickerInFlight || _pickerScheduled) return;
    _pickerScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 700), () {
        _pickerScheduled = false;
        if (context.mounted) {
          _pickVideo(context, source, callback ?? onVideoSelected);
        }
      });
    });
  }

  Future<void> _showVideoSourceSheet(
    BuildContext context,
    ValueChanged<XFile?>? callback,
  ) async {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final onSurface = theme.colorScheme.onSurface;

    if (context.mounted) {
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        ),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: EdgeInsets.all(24.w),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Select video from',
                  style: GoogleFonts.outfit(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w600,
                    color: onSurface,
                  ),
                ),
                SizedBox(height: 20.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _VideoSourceOption(
                      icon: Icons.camera_alt_rounded,
                      label: 'Camera',
                      onTap: () {
                        Navigator.pop(ctx);
                        _schedulePickVideo(
                          context,
                          ImageSource.camera,
                          callback,
                        );
                      },
                    ),
                    SizedBox(width: 24.w),
                    _VideoSourceOption(
                      icon: Icons.photo_library_rounded,
                      label: 'Gallery',
                      onTap: () {
                        Navigator.pop(ctx);
                        _schedulePickVideo(
                          context,
                          ImageSource.gallery,
                          callback,
                        );
                      },
                    ),
                  ],
                ),
                SizedBox(height: 16.h),
              ],
            ),
          ),
        ),
      );
    }
  }

  Future<void> _pickVideo(
    BuildContext context,
    ImageSource source,
    ValueChanged<XFile?>? callback,
  ) async {
    if (_pickerInFlight) return;
    _pickerInFlight = true;
    try {
      // Do not pass maxDuration: it only affects camera recording on Android and
      // can misbehave on some devices; we enforce length after pick instead.
      final XFile? file = await _imagePicker.pickVideo(source: source);
      if (file == null || !context.mounted) return;

      final XFile localFile;
      try {
        localFile = await _materializePickedVideoIfNeeded(file, source: source);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Could not access video file: $e'),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Theme.of(context).colorScheme.errorContainer,
            ),
          );
        }
        return;
      }
      if (!context.mounted) return;

      final duration = await _probeVideoDuration(localFile.path);
      if (!context.mounted) return;

      final maxAllowed = isAi ? aiTotalDurationSec : 90;
      if (duration != null && duration > Duration(seconds: maxAllowed)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Video must be $maxAllowed seconds or less (your video is ${duration.inSeconds} sec)',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Theme.of(context).colorScheme.errorContainer,
          ),
        );
        return;
      }

      if (duration == null) {
        debugPrint(
          '[CreateReel] Duration unknown after probes; allowing selection.',
        );
      }

      var pathOut = localFile.path;
      if (!kIsWeb) {
        // Bitrate gate needs duration; when unknown, assume a moderate clip length
        // so we do not treat every file as infinitely high bitrate.
        final durForCompress = duration ?? const Duration(seconds: 45);
        final sizeBytes = await File(localFile.path).length();
        final sizeMb = sizeBytes / (1024 * 1024);
        final secs = durForCompress.inSeconds <= 0
            ? 1
            : durForCompress.inSeconds;
        final bitrateKbps = ((sizeBytes * 8) / secs / 1000).round();
        // iPhone videos are QuickTime .MOV, usually HEVC (10-bit HDR on newer
        // models), which some Android phones cannot play. Convert manual
        // uploads to H.264 .mp4, the format Android uploads; AI clips are
        // re-encoded later anyway.
        final convertMov = !isAi &&
            Platform.isIOS &&
            !localFile.path.toLowerCase().endsWith('.mp4');
        final needsCompress =
            convertMov ||
            sizeMb > VideoAudioMergeService.pickCompressMaxSizeMb ||
            bitrateKbps > VideoAudioMergeService.pickCompressMaxBitrateKbps;
        if (needsCompress && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Optimizing video size…'),
              duration: Duration(minutes: 5),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        try {
          pathOut = await VideoAudioMergeService.compressVideoIfNeeded(
            videoPath: localFile.path,
            duration: durForCompress,
            maxSizeMb: VideoAudioMergeService.pickCompressMaxSizeMb,
            maxBitrateKbps: VideoAudioMergeService.pickCompressMaxBitrateKbps,
            force: convertMov,
          );
        } finally {
          if (needsCompress && context.mounted) {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
          }
        }
      }

      final XFile outX;
      if (pathOut == localFile.path) {
        outX = localFile;
      } else {
        final parts = pathOut.split(RegExp(r'[/\\]'));
        final name = parts.isNotEmpty ? parts.last : 'reel_optimized.mp4';
        outX = XFile(pathOut, mimeType: 'video/mp4', name: name);
      }
      callback?.call(outX);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not pick video: $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Theme.of(context).colorScheme.errorContainer,
          ),
        );
      }
    } finally {
      _pickerInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = context.read<SubscriptionsProvider>().current;
    final subReelDuration = sub?.plan?.reelDuration ?? 90;
    debugPrint('[UploadStep] subscription reelDuration=$subReelDuration');

    // Only show durations up to what the user's plan allows.
    final allowedDurations = [45, 60, 90].where((d) => d <= subReelDuration).toList();

    final hasVideo = selectedVideo != null;
    var aiUsed = 0;
    final gridVideos = aiGridVideos;
    final gridSecs = aiGridSecs;
    if (isAi && gridSecs != null) {
      for (final s in gridSecs) {
        aiUsed += s;
      }
    }
    final clipsOk =
        isAi && gridVideos != null && gridVideos.any((e) => e != null);
    final withinBudget = !isAi || aiUsed <= aiTotalDurationSec;
    final canProceed = isAi
        ? (!aiBusy && clipsOk && withinBudget && aiUsed > 0)
        : hasVideo;
    final children = <Widget>[];

    if (isAi) {
      // Duration picker chips
      children.addAll([
        Text(
          'Reel duration',
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w600,
            color: context.themeMutedFg,
          ),
        ),
        SizedBox(height: 8.h),
        Row(
          children: [
            for (final sec in allowedDurations) ...[
              if (sec != allowedDurations.first) SizedBox(width: 10.w),
              Expanded(
                child: GestureDetector(
                  onTap: () => onDurationChanged?.call(sec),
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    decoration: BoxDecoration(
                      color: aiTotalDurationSec == sec
                          ? AppColors.primary
                          : context.themeSurface,
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(
                        color: aiTotalDurationSec == sec
                            ? AppColors.primary
                            : context.themeOutline,
                        width: 2,
                      ),
                    ),
                    child: Text(
                      '$sec sec',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        color: aiTotalDurationSec == sec
                            ? AppColors.primaryForeground
                            : context.themeFg,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: 16.h),
        _HookVideoSelectorTile(
          selectedVideoUrl: selectedHookVideoUrl,
          onTap: onHookVideoTap ?? () {},
        ),
        SizedBox(height: 12.h),
      ]);
      if (gridVideos != null &&
          gridSecs != null &&
          gridVideos.length == gridSecs.length) {
        Widget slot(int i) {
          return Expanded(
            child: Padding(
              padding: EdgeInsets.all(4.w),
              child: _AiGridVideoSlot(
                file: gridVideos[i],
                durationSec: i < gridSecs.length ? gridSecs[i] : 0,
                onTap: () => _showVideoSourceSheet(
                  context,
                  (f) => onAiGridVideoSelected?.call(i, f),
                ),
                onLongPress: gridVideos[i] != null
                    ? () => onAiGridSlotClear?.call(i)
                    : null,
              ),
            ),
          );
        }

        children.addAll([
          Row(children: [slot(0), slot(1), slot(2)]),
          SizedBox(height: 4.h),
          Row(children: [slot(3), slot(4), slot(5)]),
        ]);
      }
    }

    if (!isAi) {
      children.add(
        GestureDetector(
          onTap: onVideoSelected != null
              ? () => _showVideoSourceSheet(context, onVideoSelected)
              : () {},
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 40.h, horizontal: 32.w),
            decoration: BoxDecoration(
              color: context.themeFg.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(
                color: hasVideo ? AppColors.primary : context.themeOutline,
                width: hasVideo ? 2 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72.w,
                  height: 72.w,
                  decoration: BoxDecoration(
                    color: hasVideo
                        ? AppColors.primary.withValues(alpha: 0.1)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(color: AppColors.primary, width: 2),
                  ),
                  child: Icon(
                    hasVideo
                        ? Icons.check_circle_rounded
                        : Icons.upload_rounded,
                    size: 36.sp,
                    color: AppColors.primary,
                  ),
                ),
                SizedBox(height: 16.h),
                Text(
                  hasVideo ? 'Video selected' : 'Tap to upload',
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w600,
                    color: context.themeFg,
                  ),
                ),
                SizedBox(height: 6.h),
                Text(
                  hasVideo
                      ? 'Tap to change video'
                      : 'Watermark will be applied automatically',
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: context.themeMutedFg,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (hasVideo && selectedVideo != null) ...[
                  SizedBox(height: 8.h),
                  Text(
                    selectedVideo!.name,
                    style: TextStyle(
                      fontSize: 11.sp,
                      color: context.themeMutedFg,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 6.h),
                  Text(
                    'Duration: ${selectedVideoSec > 0 ? selectedVideoSec : "--"} sec',
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    if (!isAi && hasVideo && selectedVideo != null) {
      children.addAll([
        SizedBox(height: 16.h),
        Text(
          'Preview',
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w600,
            color: context.themeMutedFg,
          ),
        ),
        SizedBox(height: 8.h),
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.6,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12.r),
            child: _PreviewVideoPlayer(
              key: ValueKey<String>('upload_bottom_${selectedVideo!.path}'),
              videoPath: selectedVideo!.path,
              overlayText: 'Preview',
            ),
          ),
        ),
      ]);
    }

    children.addAll([
      SizedBox(height: 24.h),
      if (isAi && aiBusy && progressListenable != null) ...[
        _AiProgressView(
          listenable: progressListenable!,
          visibleStageKeys: const {_AiProgressKeys.prepareVideo},
        ),
        SizedBox(height: 12.h),
      ],
      SizedBox(
        height: 52.h,
        width: double.infinity,
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primaryGradientStart, Color(0xFFE85D2C)],
            ),
            borderRadius: BorderRadius.circular(16.r),
            boxShadow: [
              BoxShadow(
                color: context.themeFg.withValues(alpha: 0.15),
                blurRadius: 12,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: canProceed ? () => onNext() : null,
              borderRadius: BorderRadius.circular(16.r),
              child: Center(
                child: Text(
                  isAi ? (aiBusy ? 'Preparing...' : 'Prepare') : 'Preview >',
                  style: TextStyle(
                    color: canProceed
                        ? AppColors.primaryForeground
                        : AppColors.primaryForeground.withValues(alpha: 0.5),
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      SizedBox(height: 24.h),
    ]);

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// Pinned below the stepper on AI upload — shows duration used vs budget.
class _SegmentDurationStickyBar extends StatelessWidget {
  const _SegmentDurationStickyBar({
    required this.totalLimitSec,
    required this.usedSec,
  });

  final int totalLimitSec;
  final int usedSec;

  @override
  Widget build(BuildContext context) {
    final warn = usedSec > totalLimitSec;
    final ratio = totalLimitSec == 0
        ? 0.0
        : (usedSec / totalLimitSec).clamp(0.0, 1.0);
    final badColor = Colors.red.shade600;
    final caption = warn
        ? 'Used ${usedSec}s / ${totalLimitSec}s  •  Over by ${usedSec - totalLimitSec}s'
        : 'Used ${usedSec}s / ${totalLimitSec}s  •  ${totalLimitSec - usedSec}s left';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          caption,
          style: TextStyle(
            fontSize: 11.sp,
            fontWeight: FontWeight.w600,
            color: warn ? badColor : context.themeMutedFg,
          ),
        ),
        SizedBox(height: 6.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(99.r),
          child: LinearProgressIndicator(
            minHeight: 8.h,
            value: ratio,
            backgroundColor: context.themeOutline.withValues(alpha: 0.35),
            valueColor: AlwaysStoppedAnimation<Color>(
              warn ? badColor : AppColors.primary,
            ),
          ),
        ),
        if (warn)
          Padding(
            padding: EdgeInsets.only(top: 6.h),
            child: Text(
              'Total duration exceeded. Remove/replace clips to continue.',
              style: TextStyle(
                fontSize: 11.sp,
                color: badColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }
}

class _AiGridVideoSlot extends StatelessWidget {
  const _AiGridVideoSlot({
    required this.file,
    required this.durationSec,
    required this.onTap,
    this.onLongPress,
  });

  final XFile? file;
  final int durationSec;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final has = file != null;
    return Material(
      color: context.themeSurface,
      borderRadius: BorderRadius.circular(12.r),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12.r),
        child: Container(
          height: 92.h,
          padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 8.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(
              color: has ? AppColors.primary : context.themeOutline,
              width: has ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                has ? Icons.check_circle_rounded : Icons.add_rounded,
                size: 30.sp,
                color: has ? Colors.green : context.themeMutedFg,
              ),
              if (has && durationSec > 0) ...[
                SizedBox(height: 6.h),
                Text(
                  '${durationSec}s',
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HookVideoSelectorTile extends StatelessWidget {
  const _HookVideoSelectorTile({required this.onTap, this.selectedVideoUrl});

  final String? selectedVideoUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isSelected = (selectedVideoUrl ?? '').trim().isNotEmpty;
    return Material(
      color: context.themeSurface,
      borderRadius: BorderRadius.circular(14.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14.r),
        child: Container(
          padding: EdgeInsets.all(12.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14.r),
            border: Border.all(color: context.themeOutline),
          ),
          child: Row(
            children: [
              Container(
                width: 56.w,
                height: 56.w,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10.r),
                  color: AppColors.primary.withValues(alpha: 0.1),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  color: AppColors.primary,
                  size: 26.sp,
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hook video (optional)',
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: context.themeFg,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      isSelected
                          ? 'Hook video selected ✓'
                          : 'Pick intro hook from library',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: context.themeMutedFg,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.themeMutedFg),
            ],
          ),
        ),
      ),
    );
  }
}

class _HookVideoPickerScreen extends StatefulWidget {
  const _HookVideoPickerScreen({this.initiallySelectedId});

  final String? initiallySelectedId;

  @override
  State<_HookVideoPickerScreen> createState() => _HookVideoPickerScreenState();
}

class _HookVideoPickerScreenState extends State<_HookVideoPickerScreen> {
  static const int _pageSize = 20;

  // Key = video URL
  final Map<String, VideoPlayerController> _controllers = {};
  final ScrollController _scrollController = ScrollController();

  final List<HookVideoModel> _videos = [];
  final Set<String> _videoIds = {};
  int _page = 0;
  bool _hasMore = true;
  bool _loadingPage = false;
  bool _firstLoadDone = false;
  bool _loadFailed = false;

  String? _selectedId;
  String? _playingUrl;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initiallySelectedId;
    _loadNextPage();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    super.dispose();
  }

  Future<void> _loadNextPage() async {
    if (_loadingPage || !_hasMore) return;
    setState(() {
      _loadingPage = true;
      _loadFailed = false;
    });

    final next = _page + 1;
    try {
      final res = await ApiService.getHookVideos(page: next, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _page = next;
        // An empty page means there is nothing left, whatever the server claims.
        _hasMore = res.hasMore && res.hooks.isNotEmpty;
        for (final v in res.hooks) {
          // Guard against duplicates if a page boundary shifts server-side.
          if (v.videoUrl.isEmpty || !_videoIds.add(v.id)) continue;
          _videos.add(v);
        }
      });
    } catch (e) {
      debugPrint('[HookPicker] Failed to load page $next: $e');
      if (!mounted) return;
      setState(() => _loadFailed = true);
    } finally {
      if (mounted) {
        setState(() {
          _loadingPage = false;
          _firstLoadDone = true;
        });
      }
    }
  }

  /// Reload from page 1, keeping the current grid on screen until it arrives.
  Future<void> _refresh() async {
    if (_loadingPage) return;
    setState(() {
      _loadingPage = true;
      _loadFailed = false;
    });
    try {
      final res = await ApiService.getHookVideos(page: 1, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _videos
          ..clear()
          ..addAll(res.hooks.where((v) => v.videoUrl.isNotEmpty));
        _videoIds
          ..clear()
          ..addAll(_videos.map((v) => v.id));
        _page = 1;
        _hasMore = res.hasMore && res.hooks.isNotEmpty;
      });
    } catch (e) {
      debugPrint('[HookPicker] Refresh failed: $e');
      if (!mounted) return;
      setState(() => _loadFailed = true);
    } finally {
      if (mounted) {
        setState(() {
          _loadingPage = false;
          _firstLoadDone = true;
        });
      }
    }
  }

  /// First tap selects the video; second tap (on already-selected) toggles play/pause.
  Future<void> _onTapVideo(HookVideoModel video) async {
    if (_loading) return;
    _loading = true;
    final url = video.videoUrl;
    final alreadySelected = video.id == _selectedId;
    try {
      // Only one hook plays at a time, so release every other decoder instead
      // of holding one per tapped video — that pool grows with every page.
      for (final entry in _controllers.entries.toList()) {
        if (entry.key == url) continue;
        _controllers.remove(entry.key);
        try {
          await entry.value.pause();
        } catch (_) {
          // Already gone — disposing is all that matters.
        }
        await entry.value.dispose();
      }
      if (_playingUrl != null && _playingUrl != url) {
        _playingUrl = null;
      }

      final ctrl = _controllers.putIfAbsent(
        url,
        () => VideoPlayerController.networkUrl(Uri.parse(url)),
      );
      if (!ctrl.value.isInitialized) {
        if (mounted) setState(() {}); // show loading spinner
        await ctrl.initialize();
      }
      await ctrl.setLooping(true);

      if (alreadySelected && ctrl.value.isPlaying) {
        await ctrl.pause();
        if (!mounted) return;
        setState(() => _playingUrl = null);
      } else {
        await ctrl.play();
        if (!mounted) return;
        setState(() {
          _selectedId = video.id;
          _playingUrl = url;
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not play hook video: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      _loading = false;
    }
  }

  void _useSelected() {
    final id = _selectedId;
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a hook video first'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_videos.isEmpty) return;
    final video = _videos.firstWhere(
      (v) => v.id == id,
      orElse: () => _videos.first,
    );
    Navigator.of(context).pop(video);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select hook video'),
        actions: [
          TextButton(onPressed: _useSelected, child: const Text('Use')),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (!_firstLoadDone && _videos.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_videos.isEmpty) return _buildEmptyState();

    return CustomScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.all(16.w),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12.w,
              mainAxisSpacing: 12.h,
              childAspectRatio: 0.75,
            ),
            delegate: SliverChildBuilderDelegate(
              _buildVideoTile,
              childCount: _videos.length,
            ),
          ),
        ),
        SliverToBoxAdapter(child: _buildListFooter()),
      ],
    );
  }

  /// Empty / failed first load — pull to refresh or tap retry.
  Widget _buildEmptyState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 80.h),
      children: [
        Icon(
          Icons.video_collection_outlined,
          size: 48.sp,
          color: context.themeMutedFg,
        ),
        SizedBox(height: 12.h),
        Text(
          _loadFailed
              ? 'Could not load hook videos.'
              : 'No hook videos available.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.sp, color: context.themeMutedFg),
        ),
        SizedBox(height: 12.h),
        Center(
          child: TextButton(onPressed: _refresh, child: const Text('Retry')),
        ),
      ],
    );
  }

  /// Bottom-of-grid footer: spinner while the next page loads, retry on failure.
  Widget _buildListFooter() {
    if (_loadingPage) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 20.h),
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    // Nothing left on the server — no button to show.
    if (!_hasMore) return SizedBox(height: 16.h);

    return Padding(
      padding: EdgeInsets.fromLTRB(0, 8.h, 0, 20.h),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: _loadNextPage,
          icon: Icon(
            _loadFailed ? Icons.refresh_rounded : Icons.expand_more_rounded,
            size: 18.sp,
            color: AppColors.primary,
          ),
          label: Text(
            _loadFailed ? 'Retry' : 'Load more',
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.symmetric(horizontal: 22.w, vertical: 12.h),
            side: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24.r),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoTile(BuildContext context, int index) {
    final video = _videos[index];
    final url = video.videoUrl;
    final ctrl = _controllers[url];
    final isSelected = video.id == _selectedId;
    final isPlaying = url == _playingUrl && (ctrl?.value.isPlaying ?? false);
    final isInitializing = ctrl != null && !ctrl.value.isInitialized;

    return Material(
      color: context.themeSurface,
      borderRadius: BorderRadius.circular(14.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(14.r),
        onTap: () => _onTapVideo(video),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14.r),
            border: Border.all(
              color: isSelected ? AppColors.primary : context.themeOutline,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(13.r),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Thumbnail from server (shown always as background)
                      if (video.thumbnailUrl != null)
                        Image.network(
                          video.thumbnailUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: Colors.black,
                            child: const Icon(
                              Icons.video_collection_rounded,
                              color: Colors.white38,
                              size: 36,
                            ),
                          ),
                        )
                      else
                        Container(color: Colors.black),

                      // Video player overlay when playing
                      if (ctrl != null && ctrl.value.isInitialized && isPlaying)
                        FittedBox(
                          fit: BoxFit.cover,
                          child: SizedBox(
                            width: ctrl.value.size.width,
                            height: ctrl.value.size.height,
                            child: VideoPlayer(ctrl),
                          ),
                        ),

                      // Loading spinner while initializing
                      if (isInitializing)
                        const Center(
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        ),

                      // Play / pause icon overlay
                      if (!isInitializing)
                        Center(
                          child: Icon(
                            isPlaying
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_filled_rounded,
                            color: Colors.white.withValues(alpha: 0.85),
                            size: 40.sp,
                          ),
                        ),

                      // Duration badge – bottom left
                      if (video.durationSec != null)
                        Positioned(
                          bottom: 6.h,
                          left: 6.w,
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6.w,
                              vertical: 2.h,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(4.r),
                            ),
                            child: Text(
                              '${video.durationSec}s',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),

                      // Selected checkmark – top right
                      if (isSelected)
                        Positioned(
                          top: 6.h,
                          right: 6.w,
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              Icons.check_rounded,
                              color: AppColors.primaryForeground,
                              size: 14.sp,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 8.w,
                  vertical: 6.h,
                ),
                child: Text(
                  'Hook ${index + 1}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w600,
                    color: isSelected ? AppColors.primary : context.themeFg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VideoSourceOption extends StatelessWidget {
  const _VideoSourceOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16.r),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56.w,
                height: 56.w,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16.r),
                ),
                child: Icon(icon, size: 28.sp, color: AppColors.primary),
              ),
              SizedBox(height: 8.h),
              Text(
                label,
                style: GoogleFonts.spaceGrotesk(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: context.themeFg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewStep extends StatefulWidget {
  const _PreviewStep({
    required this.onPublish,
    this.videoFile,
    this.networkVideoUrl,
    this.saveEdits = false,
    this.loading = false,
  });

  final Future<void> Function() onPublish;
  final XFile? videoFile;
  final String? networkVideoUrl;
  final bool saveEdits;
  final bool loading;

  @override
  State<_PreviewStep> createState() => _PreviewStepState();
}

class _PreviewStepState extends State<_PreviewStep> {
  bool _downloadBusy = false;

  Future<void> _onDownloadLocal() async {
    if (_downloadBusy || kIsWeb || widget.videoFile == null) return;
    setState(() => _downloadBusy = true);
    try {
      bool noWatermark = false;
      try {
        final sub = context.read<SubscriptionsProvider>().current;
        noWatermark = sub?.plan?.reelDuration == 90;
      } catch (_) {}
      await exportWatermarkedVideoToGallery(
        context: context,
        inputVideoPath: widget.videoFile!.path,
        reelId: 'create_reel_manual',
        skipWatermark: noWatermark,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Download complete'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save video: $e'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Theme.of(context).colorScheme.errorContainer,
        ),
      );
    } finally {
      if (mounted) setState(() => _downloadBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final safeWidth = screenWidth.isFinite && screenWidth > 0
        ? screenWidth
        : 400.0;
    final previewHeight = safeWidth * 14 / 9;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: previewHeight,
          child: OverflowBox(
            maxWidth: safeWidth,
            alignment: Alignment.center,
            child: SizedBox(
              width: safeWidth,
              height: previewHeight,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12.r),
                child: widget.videoFile != null
                    ? _PreviewVideoPlayer(
                        videoPath: widget.videoFile!.path,
                        overlayText: 'Preview',
                      )
                    : (widget.networkVideoUrl != null &&
                          widget.networkVideoUrl!.trim().isNotEmpty)
                    ? _PreviewVideoPlayer(
                        networkUrl: widget.networkVideoUrl!.trim(),
                        overlayText: 'Preview',
                      )
                    : _PreviewPlaceholder(),
              ),
            ),
          ),
        ),
        SizedBox(height: 24.h),
        SizedBox(
          height: 52.h,
          width: double.infinity,
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.primaryGradientStart, Color(0xFFE85D2C)],
              ),
              borderRadius: BorderRadius.circular(16.r),
              boxShadow: [
                BoxShadow(
                  color: context.themeFg.withValues(alpha: 0.15),
                  blurRadius: 12,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.loading ? null : () => widget.onPublish(),
                borderRadius: BorderRadius.circular(16.r),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.loading) ...[
                        SizedBox(
                          width: 18.w,
                          height: 18.w,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppColors.primaryForeground,
                            ),
                          ),
                        ),
                        SizedBox(width: 10.w),
                      ],
                      Text(
                        widget.loading ? 'Publishing...' : 'Publish Reel',
                        style: TextStyle(
                          color: AppColors.primaryForeground,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (!widget.loading) ...[
                        SizedBox(width: 8.w),
                        Icon(
                          Icons.send_rounded,
                          size: 20.sp,
                          color: AppColors.primaryForeground,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: 32.h),
      ],
    );
  }
}

class _PreviewPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.themeFg.withValues(alpha: 0.06),
        border: Border.all(color: context.themeOutline, width: 1),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.play_circle_outline_rounded,
              size: 56.sp,
              color: context.themeMutedFg,
            ),
            SizedBox(height: 10.h),
            Text(
              'Reel Preview',
              style: TextStyle(fontSize: 14.sp, color: context.themeMutedFg),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewVideoPlayer extends StatefulWidget {
  _PreviewVideoPlayer({
    super.key,
    this.videoPath,
    this.networkUrl,
    this.overlayText,
  }) : assert(
         (videoPath != null && videoPath.isNotEmpty) ||
             (networkUrl != null && networkUrl.isNotEmpty),
       );

  final String? videoPath;
  final String? networkUrl;
  final String? overlayText;

  @override
  State<_PreviewVideoPlayer> createState() => _PreviewVideoPlayerState();
}

class _PreviewVideoPlayerState extends State<_PreviewVideoPlayer> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    final net = widget.networkUrl?.trim() ?? '';
    if (net.isNotEmpty) {
      final uri = Uri.tryParse(net);
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        if (mounted) setState(() => _error = true);
        return;
      }
      _controller = VideoPlayerController.networkUrl(uri);
    } else {
      final path = widget.videoPath?.trim() ?? '';
      if (path.isEmpty) {
        if (mounted) setState(() => _error = true);
        return;
      }
      final file = File(path);
      if (!file.existsSync()) {
        if (mounted) setState(() => _error = true);
        return;
      }
      _controller = VideoPlayerController.file(file);
    }
    try {
      await _controller!.initialize();
      if (!mounted) return;
      setState(() => _initialized = true);
      _controller!.setLooping(true);
      _controller!.play();
    } catch (_) {
      await _controller?.dispose();
      _controller = null;
      if (mounted) setState(() => _error = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlay() {
    final controller = _controller;
    if (!_initialized || controller == null) return;
    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: context.themeFg.withValues(alpha: 0.06),
          border: Border.all(color: context.themeOutline, width: 1),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 48.sp,
                color: context.themeMutedFg,
              ),
              SizedBox(height: 8.h),
              Text(
                'Video could not be loaded',
                style: TextStyle(fontSize: 14.sp, color: context.themeFg),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    if (!_initialized) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: context.themeFg.withValues(alpha: 0.06),
          border: Border.all(color: context.themeOutline, width: 1),
        ),
        child: Center(
          child: SizedBox(
            width: 32.w,
            height: 32.w,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: context.themeFg.withValues(alpha: 0.06),
          border: Border.all(color: context.themeOutline, width: 1),
        ),
        child: Center(
          child: SizedBox(
            width: 32.w,
            height: 32.w,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }
    final size = controller.value.size;
    final w = size.width.isFinite && size.width > 0 ? size.width : 720.0;
    final h = size.height.isFinite && size.height > 0 ? size.height : 1280.0;

    return GestureDetector(
      onTap: _togglePlay,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.black,
          border: Border.all(color: context.themeOutline, width: 1),
        ),
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: w / h,
                child: VideoPlayer(controller),
              ),
            ),
            if (widget.overlayText != null &&
                widget.overlayText!.trim().isNotEmpty)
              Positioned(
                left: 16.w,
                right: 16.w,
                bottom: 16.h,
                child: Center(
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 14.w,
                      vertical: 8.h,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    child: Text(
                      widget.overlayText!,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (!controller.value.isPlaying)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: 0,
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 64.0,
                  color: AppColors.primaryForeground,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
