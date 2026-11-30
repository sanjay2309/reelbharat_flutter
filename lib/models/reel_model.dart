import 'dart:convert';

/// Reel from get-reels API
class ReelModel {
  const ReelModel({
    required this.id,
    required this.userId,
    required this.categoryId,
    required this.reelTitle,
    required this.price,
    required this.location,
    required this.videoUrl,
    required this.isBoosted,
    this.isAi,

    /// Video length in seconds when API sends `reel_duration` (e.g. my-listings, detail).
    this.reelDuration,
    this.reelThumb,
    this.fullName,
    this.seller,
    this.mobileNo,
    this.createdDate,
    this.status,
    this.description,
    /// TTS alignment JSON from detail API.
    this.script,
    this.reelFields = const [],
    this.reelFieldsGrouped = const [],
    this.totalView,
    this.totalLike,
    this.totalComment,
    this.totalShare,
    this.saveCount,
    this.isLike,
    this.isSave,
    this.creationMethod,
    this.languageId,
  });

  final String id;
  final String userId;
  final String categoryId;
  final String reelTitle;
  final String price;
  final String location;
  final String videoUrl;
  final bool isBoosted;

  /// 1 = AI reel (Create Reel With Us), 0 = manual upload. Null if backend omits.
  final int? isAi;

  /// Seconds (e.g. 90). Used for boost `get-plans?reel_duration=`.
  final int? reelDuration;

  /// Poster path/URL from API (`reel_thumb` and aliases — parsed in fromJson).
  final String? reelThumb;
  final String? fullName;

  /// Seller name (some APIs return `seller` instead of `full_name`).
  final String? seller;
  final String? mobileNo;
  final String? createdDate;
  final String? description;
  /// Raw JSON string from API (`script` / aliases). Null if backend omits it.
  final String? script;
  final String? status;

  /// Flat list (older response) from `reel_fields`.
  final List<ReelFieldValue> reelFields;

  /// Group-wise list from `reel_fields_grouped`.
  final List<ReelFieldGroup> reelFieldsGrouped;
  final String? totalView;
  final int? totalLike;
  final int? totalComment;
  final int? totalShare;
  final int? saveCount;

  /// 1 = liked by current user, 0 = not liked (from get-reels)
  final int? isLike;

  /// 1 = saved by current user, 0 = not saved (from get-reels)
  final int? isSave;

  /// How the reel was created: `'ai'` (Create Reel With Us) or `'manual'` (upload).
  /// Parsed from common API keys; null if the backend omits it (recreate defaults to manual).
  final String? creationMethod;

  /// Template language for category fields (`language_id` from get-reels / detail).
  final int? languageId;

  /// Fills [creationMethod] / [languageId] from the home feed when detail API omits them.
  ReelModel withCreationMethodFallback(
    String? feedCreationMethod, {
    int? feedLanguageId,
  }) {
    final nextCreation = creationMethod ?? feedCreationMethod;
    final nextLanguage = languageId ?? feedLanguageId;
    if (nextCreation == creationMethod && nextLanguage == languageId) {
      return this;
    }
    return ReelModel(
      id: id,
      userId: userId,
      categoryId: categoryId,
      reelTitle: reelTitle,
      price: price,
      location: location,
      videoUrl: videoUrl,
      isBoosted: isBoosted,
      isAi: isAi,
      reelDuration: reelDuration,
      reelThumb: reelThumb,
      fullName: fullName,
      seller: seller,
      mobileNo: mobileNo,
      createdDate: createdDate,
      status: status,
      description: description,
      script: script,
      reelFields: reelFields,
      reelFieldsGrouped: reelFieldsGrouped,
      totalView: totalView,
      totalLike: totalLike,
      totalComment: totalComment,
      totalShare: totalShare,
      saveCount: saveCount,
      isLike: isLike,
      isSave: isSave,
      creationMethod: nextCreation,
      languageId: nextLanguage,
    );
  }

  factory ReelModel.fromJson(Map<String, dynamic> json) {
    String? str(dynamic v) {
      final s = v?.toString();
      return (s != null && s.isNotEmpty) ? s : null;
    }

    bool boolish(dynamic v) {
      if (v == true) return true;
      final s = (v ?? '').toString().trim().toLowerCase();
      return s == '1' || s == 'true' || s == 'yes';
    }

    Map<String, dynamic>? asMap(dynamic v) {
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
      return null;
    }

    List<Map<String, dynamic>> asListOfMaps(dynamic v) {
      if (v is! List) return const [];
      final out = <Map<String, dynamic>>[];
      for (final e in v) {
        final m = asMap(e);
        if (m != null) out.add(m);
      }
      return out;
    }

    final flatFields = asListOfMaps(
      json['reel_fields'],
    ).map(ReelFieldValue.fromJson).toList();
    final grouped = asListOfMaps(
      json['reel_fields_grouped'],
    ).map(ReelFieldGroup.fromJson).toList();

    return ReelModel(
      id: (json['id'] ?? json['reel_id'] ?? json['listing_id'] ?? '')
          .toString(),
      userId: (json['user_id'] ?? '').toString(),
      categoryId: (json['category_id'] ?? '').toString(),
      reelTitle: _titleFromJson(json, [
        ...grouped.expand((g) => g.fields),
        ...flatFields,
      ]),
      price: (json['price'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      videoUrl: (json['video_url'] ?? '').toString(),
      isBoosted: boolish(
        json['is_boosted'] ?? json['isBoosted'] ?? json['boosted'],
      ),
      isAi: _parseIntOrBool(
        _first(json, ['is_ai', 'isAi', 'ai_reel', 'is_ai_reel']),
      ),
      reelDuration: _parseInt(_first(json, ['reel_duration', 'reelDuration'])),
      reelThumb: _thumbFieldFromJson(json),
      fullName: str(json['full_name']),
      seller: str(json['seller'] ?? json['seller_name']),
      mobileNo: str(
        _first(json, ['mobile_no', 'seller_phone', 'seller_mobile', 'phone']),
      ),
      createdDate: str(json['created_date']),
      status: str(json['status']),
      description: str(json['description']),
      script: _scriptFromJson(json),
      reelFields: flatFields,
      reelFieldsGrouped: grouped,
      totalView: str(
        _first(json, [
          'total_view',
          'view_count',
          'viewCount',
          'views',
          'total_views',
          'totalViews',
        ]),
      ),
      totalLike: _parseInt(
        _first(json, [
          'total_like',
          'like_total_count',
          'like_count',
          'likes',
          'total_likes',
        ]),
      ),
      totalComment: _parseInt(
        _first(json, [
          'total_comment',
          'total_comments',
          'comment_count',
          'comments',
        ]),
      ),
      totalShare: _parseInt(
        _first(json, [
          'total_share',
          'share_count',
          'share_total_count',
          'shares',
          'total_shares',
        ]),
      ),
      saveCount: _parseInt(
        _first(json, [
          'save_count',
          'saved_total_count',
          'saved_count',
          'total_save',
          'total_saved',
          'saves',
        ]),
      ),
      isLike: _parseIntOrBool(_first(json, ['is_like', 'is_liked'])),
      isSave: _parseIntOrBool(_first(json, ['is_save', 'is_saved'])),
      creationMethod: _parseCreationMethod(json),
      languageId: _parseInt(_first(json, ['language_id', 'languageId'])),
    );
  }

  /// Normalizes `script` from string or embedded JSON object.
  /// The backend fills `reel_title` only from a field labelled exactly
  /// "Business Name / Title", and sends null otherwise even when the name was
  /// saved. Fall back to that field's value, matched like the detail screen.
  static String _titleFromJson(
    Map<String, dynamic> json,
    List<ReelFieldValue> fields,
  ) {
    final direct = (json['reel_title'] ?? '').toString().trim();
    if (direct.isNotEmpty) return direct;
    for (final f in fields) {
      final l = f.fieldLabel.trim().toLowerCase();
      final v = f.fieldValue.trim();
      if (v.isEmpty) continue;
      if ((l.contains('business') && l.contains('title')) ||
          l.contains('business name') ||
          (l.contains('title') && !l.contains('reel') && !l.contains('user'))) {
        return v;
      }
    }
    return '';
  }

  static String? _scriptFromJson(Map<String, dynamic> json) {
    final v = _first(json, [
      'script',
      'reel_script',
      'tts_script',
      'alignment_script',
      'script_json',
    ]);
    if (v == null) return null;
    if (v is String) {
      final t = v.trim();
      return t.isEmpty ? null : t;
    }
    try {
      return jsonEncode(v);
    } catch (_) {
      return v.toString();
    }
  }

  static String? _parseCreationMethod(Map<String, dynamic> json) {
    dynamic raw = _first(json, [
      'creation_method',
      'reel_creation_type',
      'create_type',
      'reel_type',
      'listing_type',
      'reel_source',
      'upload_type',
    ]);
    if (raw != null) {
      final s = raw.toString().trim().toLowerCase();
      if (s == 'ai' ||
          s == '1' ||
          s.contains('ai_reel') ||
          s.contains('create_reel_with_us') ||
          s.contains('with_us') ||
          s.contains('automated')) {
        return 'ai';
      }
      if (s == 'manual' ||
          s == '0' ||
          s.contains('upload') ||
          s.contains('manual')) {
        return 'manual';
      }
    }
    final aiFlag = _first(json, ['is_ai', 'ai_reel', 'is_ai_reel', 'isAi']);
    if (aiFlag == true || aiFlag == 1 || aiFlag == '1') return 'ai';
    if (aiFlag == false || aiFlag == 0 || aiFlag == '0') return 'manual';
    return null;
  }

  /// Backend thumbnail: primary `reel_thumb`, plus common aliases (same file server sends).
  static String? _thumbFieldFromJson(Map<String, dynamic> json) {
    const keys = <String>[
      'reel_thumb',
      'reel_thumbnail',
      'thumbnail_url',
      'thumb_url',
      'video_thumb',
      'thumb',
      'reel_image',
    ];
    for (final k in keys) {
      final v = json[k];
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isNotEmpty) return s;
    }
    return null;
  }

  static dynamic _first(Map<String, dynamic> json, List<String> keys) {
    for (final k in keys) {
      final v = json[k];
      if (v != null) return v;
    }
    return null;
  }

  static int? _parseInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    return int.tryParse(v.toString());
  }

  static int? _parseIntOrBool(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is bool) return v ? 1 : 0;
    final n = int.tryParse(v.toString());
    if (n != null) return n;
    if (v.toString().toLowerCase() == 'true') return 1;
    if (v.toString().toLowerCase() == 'false') return 0;
    return null;
  }
}

class ReelFieldValue {
  const ReelFieldValue({
    required this.id,
    required this.fieldId,
    required this.fieldValue,
    required this.fieldLabel,
    required this.fieldType,
    required this.fieldGroup,
    required this.isRequired,
    required this.ordering,
  });

  final int id;
  final int fieldId;
  final String fieldValue;
  final String fieldLabel;
  final String fieldType;
  final String fieldGroup;
  final bool isRequired;
  final int ordering;

  static int _asInt(dynamic v) => int.tryParse((v ?? '').toString()) ?? 0;
  static bool _asBool(dynamic v) {
    if (v == true) return true;
    if (v == 1 || v == '1') return true;
    if (v is String && v.toLowerCase() == 'true') return true;
    return false;
  }

  factory ReelFieldValue.fromJson(Map<String, dynamic> json) {
    return ReelFieldValue(
      id: _asInt(json['id']),
      fieldId: _asInt(json['field_id']),
      fieldValue: (json['field_value'] ?? '').toString(),
      fieldLabel: (json['field_label'] ?? json['field_lable'] ?? '').toString(),
      fieldType: (json['field_type'] ?? '').toString(),
      fieldGroup: (json['field_group'] ?? '').toString(),
      isRequired: _asBool(json['is_required']),
      ordering: _asInt(json['ordering']),
    );
  }
}

class ReelFieldGroup {
  const ReelFieldGroup({required this.group, required this.fields});

  final String group;
  final List<ReelFieldValue> fields;

  factory ReelFieldGroup.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? asMap(dynamic v) {
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
      return null;
    }

    final list = json['fields'] is List ? json['fields'] as List : const [];
    final fields = list
        .map(asMap)
        .whereType<Map<String, dynamic>>()
        .map(ReelFieldValue.fromJson)
        .toList();
    fields.sort((a, b) => a.ordering.compareTo(b.ordering));
    return ReelFieldGroup(
      group: (json['group'] ?? '').toString(),
      fields: fields,
    );
  }
}
