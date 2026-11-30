import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/api/api_client.dart';
import '../utils/create_reel_log.dart';
import '../models/category_field_model.dart';
import '../models/category_model.dart';
import '../models/language_model.dart';
import '../models/onboarding_item.dart';
import '../models/notification_model.dart';
import '../models/reel_model.dart';
import '../models/saved_listing_model.dart';
import '../models/state_model.dart';
import '../models/razorpay_order_session.dart';
import '../models/template_model.dart';
import '../models/user_model.dart';
import '../models/city_model.dart';
import '../models/plans_model.dart';
import '../models/subscription_model.dart';
import '../models/chat_model.dart';
import '../models/hook_video_model.dart';

/// Treats response as successful if `success` **or** `status` is truthy (bool true, 1, "1", "true").
bool _apiOk(Map<String, dynamic> map) {
  bool truthy(Object? v) {
    if (v == true) return true;
    if (v == 1 || v == '1') return true;
    if (v is String && v.toLowerCase() == 'true') return true;
    return false;
  }

  Object? pick(Iterable<String> keys) {
    for (final k in keys) {
      if (map.containsKey(k)) return map[k];
    }
    return null;
  }

  return truthy(pick(['success', 'Success'])) ||
      truthy(pick(['status', 'Status']));
}

/// `jsonDecode` / nested `data` may be `Map` but not `Map<String, dynamic>` at runtime — normalize.
Map<String, dynamic>? _asJsonMap(dynamic decoded) {
  if (decoded is Map<String, dynamic>) return decoded;
  if (decoded is Map) return Map<String, dynamic>.from(decoded);
  return null;
}

List<Map<String, dynamic>> _mapList(dynamic data) {
  if (data is! List) return [];
  final out = <Map<String, dynamic>>[];
  for (final e in data) {
    final m = _asJsonMap(e);
    if (m != null) out.add(m);
  }
  return out;
}

bool _okHttp(int code) => code >= 200 && code < 300;

String _compactLogBody(String body, {int maxChars = 1200}) {
  final t = body.trim();
  if (t.length <= maxChars) return t;
  return '${t.substring(0, maxChars)}… (${t.length} chars total)';
}

String _areaFallbackToken(String input) {
  final raw = input.trim();
  if (raw.isEmpty) return '';
  final beforeComma = raw.split(',').first.trim();
  final words = beforeComma
      .split(RegExp(r'\s+'))
      .where((e) => e.trim().isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  return words.first.trim();
}

/// JWT from login/register: root `token` / `access_token` / `auth_token`, or same keys inside `data`.
String? _resolveAuthToken(
  Map<String, dynamic> map,
  Map<String, dynamic>? data,
) {
  for (final v in [map['token'], map['access_token'], map['auth_token']]) {
    final s = v?.toString().trim();
    if (s != null && s.isNotEmpty) return s;
  }
  if (data != null) {
    for (final v in [data['token'], data['access_token'], data['auth_token']]) {
      final s = v?.toString().trim();
      if (s != null && s.isNotEmpty) return s;
    }
  }
  return null;
}

/// [UserModel] from `data` with token merged from any common response shape.
UserModel? _userFromAuthResponse(Map<String, dynamic> map) {
  final data = _asJsonMap(map['data']);
  if (data == null) return null;
  var user = UserModel.fromJson(data);
  final token = _resolveAuthToken(map, data);
  if (token != null && token.isNotEmpty) {
    final existing = user.authToken?.trim();
    if (existing == null || existing.isEmpty) {
      user = user.copyWith(authToken: token);
    }
  }
  return user;
}

/// Puts login/register JWT on [ApiClient] for `Authorization: Bearer …` on later calls.
void _applyAuthTokenFromAuthResponse(Map<String, dynamic> map) {
  final data = _asJsonMap(map['data']);
  final t = _resolveAuthToken(map, data);
  if (t != null && t.isNotEmpty) ApiClient.setAuthToken(t);
}

/// API calls — provider ma nathi, direct service through call thay
class ApiService {
  ApiService._();

  static final ApiService _instance = ApiService._();
  static ApiService get instance => _instance;

  /// Login/register are waited on with a spinner; fail fast instead of
  /// sitting on the 10-minute upload timeout when the network drops.
  static const Duration _authTimeout = Duration(seconds: 45);

  /// POST /support/submit-service-request — JSON: name, email, subject, message.
  static Future<({bool success, String message})> submitServiceRequest({
    required String name,
    required String email,
    required String subject,
    required String message,
  }) async {
    final n = name.trim();
    final e = email.trim();
    final s = subject.trim();
    final m = message.trim();
    if (n.isEmpty) return (success: false, message: 'Name is required');
    if (e.isEmpty) return (success: false, message: 'Email is required');
    if (s.isEmpty) return (success: false, message: 'Subject is required');
    if (m.isEmpty) return (success: false, message: 'Message is required');

    final res = await ApiClient.post('/support/submit-service-request', {
      'name': n,
      'email': e,
      'subject': s,
      'message': m,
    });
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Something went wrong');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// GET /support/terms OR /support/privacy-policy
  /// Response includes `data.web_url` (full web page URL).
  static Future<String> getSupportWebUrl(String supportPath) async {
    final path = supportPath.trim().isEmpty
        ? ''
        : (supportPath.startsWith('/') ? supportPath : '/$supportPath');
    if (path.isEmpty) return '';
    final res = await ApiClient.get(path);
    if (!_okHttp(res.statusCode)) return '';
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null || !_apiOk(map)) return '';
      final data = _asJsonMap(map['data']);
      final raw = (data?['web_url'] ?? map['web_url'] ?? '').toString().trim();
      return raw;
    } catch (_) {
      return '';
    }
  }

  /// GET /category/get-languages — returns available languages for category fields.
  static Future<List<LanguageModel>> getLanguages() async {
    final res = await ApiClient.get('/category/get-languages');
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      if (!_apiOk(map)) return [];
      final data = map['data'];
      if (data is! List) return [];
      return data
          .map((e) {
            final m = _asJsonMap(e);
            return m == null ? null : LanguageModel.fromJson(m);
          })
          .whereType<LanguageModel>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// POST /reel/report-reel — JSON: reel_id, reason, description.
  static Future<({bool success, String message})> reportReel({
    required int reelId,
    required String reason,
    required String description,
  }) async {
    if (reelId <= 0) return (success: false, message: 'Invalid reel');
    final r = reason.trim();
    final d = description.trim();
    if (r.isEmpty) return (success: false, message: 'Reason is required');
    if (d.isEmpty) return (success: false, message: 'Description is required');
    final res = await ApiClient.post('/reel/report-reel', {
      'reel_id': reelId,
      'reason': r,
      'description': d,
    });
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Something went wrong');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /support/report-user — JSON: reported_user_id, reason, description,
  /// conversation_id, reel_id. Reports another user (e.g. from a chat) to the
  /// moderators; the backend saves it as a support ticket.
  static Future<({bool success, String message})> reportUser({
    required int reportedUserId,
    required String reason,
    String description = '',
    int? conversationId,
    int? reelId,
  }) async {
    if (reportedUserId <= 0) return (success: false, message: 'Invalid user');
    final r = reason.trim();
    if (r.isEmpty) return (success: false, message: 'Please choose a reason');
    try {
      final res = await ApiClient.post('/support/report-user', {
        'reported_user_id': reportedUserId,
        'reason': r,
        'description': description.trim(),
        if (conversationId != null && conversationId > 0)
          'conversation_id': conversationId,
        if (reelId != null && reelId > 0) 'reel_id': reelId,
      });
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: '');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: '');
    }
  }

  /// POST /chat/upload-image — multipart upload, returns the hosted image URL.
  static Future<({String url, String message})> uploadChatImage(
    String filePath,
  ) async {
    try {
      final res = await ApiClient.postMultipart(
        '/chat/upload-image',
        const {},
        fileKey: 'image',
        file: File(filePath),
      );
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (url: '', message: 'Upload failed');
      final message = (map['message'] ?? '').toString();
      if (!_okHttp(res.statusCode) || !_apiOk(map)) {
        return (url: '', message: message.isNotEmpty ? message : 'Upload failed');
      }
      final data = _asJsonMap(map['data']);
      final url = (data?['image_url'] ?? '').toString().trim();
      if (url.isEmpty) return (url: '', message: 'Upload returned no image URL');
      return (url: url, message: message);
    } catch (e) {
      debugPrint('[ChatImage] upload error: $e');
      return (url: '', message: 'Could not upload image. Please try again.');
    }
  }

  /// GET /hook/get-hooks — one page of active hook intro videos.
  /// Server paginates (default limit 10), so callers must page to get them all.
  static Future<({List<HookVideoModel> hooks, bool hasMore})> getHookVideos({
    int page = 1,
    int limit = 20,
  }) async {
    const empty = <HookVideoModel>[];
    final res = await ApiClient.get(
      '/hook/get-hooks',
      queryParams: {'page': '$page', 'limit': '$limit'},
    );
    debugPrint('[HookVideos] page: $page statusCode: ${res.statusCode}');
    if (!_okHttp(res.statusCode)) return (hooks: empty, hasMore: false);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (hooks: empty, hasMore: false);
      if (!_apiOk(map)) return (hooks: empty, hasMore: false);
      // Response shape: { "data": { "hooks": [...], "pagination": {...} } }
      final dataObj = _asJsonMap(map['data']);
      final hooks = _mapList(dataObj?['hooks']).map(HookVideoModel.fromJson).toList();

      final pag = _asJsonMap(dataObj?['pagination']);
      int asInt(Object? v) => int.tryParse((v ?? '').toString()) ?? 0;
      final totalPages = asInt(pag?['totalPages'] ?? pag?['total_pages']);
      final currentPage = asInt(pag?['currentPage'] ?? pag?['current_page']);
      // Fall back to "a full page came back" when the server omits pagination.
      final hasMore = totalPages > 0
          ? (currentPage > 0 ? currentPage : page) < totalPages
          : hooks.length >= limit;

      debugPrint('[HookVideos] got ${hooks.length}, hasMore: $hasMore');
      return (hooks: hooks, hasMore: hasMore);
    } catch (e) {
      debugPrint('[HookVideos] parse error: $e');
      return (hooks: empty, hasMore: false);
    }
  }

  /// GET /get-onboarding (not in Postman; kept for app onboarding UI).
  static Future<List<OnboardingItem>> getOnboarding() async {
    final res = await ApiClient.get('/onboarding/get-onboarding');
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      final success = _apiOk(map);
      final data = map['data'];
      if (!success || data == null) return [];
      return _mapList(data).map(OnboardingItem.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  /// POST /category/get-category-fields — JSON `{ "category_id": <id>, "language_id": <id> }` (Postman).
  static Future<List<CategoryFieldModel>> getCategoryFields(
    String categoryId, {
    required String languageId,
  }) async {
    if (categoryId.isEmpty) {
      throw Exception('category_id is required');
    }
    if (languageId.trim().isEmpty) {
      throw Exception('language_id is required');
    }
    final idNum = int.tryParse(categoryId.trim());
    final langNum = int.tryParse(languageId.trim());
    final res = await ApiClient.post('/category/get-category-fields', {
      'category_id': idNum ?? categoryId.trim(),
      'language_id': langNum ?? languageId.trim(),
    });
    if (kDebugMode) {
      debugPrint(
        '[category-fields] REQUEST category_id=${idNum ?? categoryId.trim()} language_id=${langNum ?? languageId.trim()}',
      );
      debugPrint(
        '[category-fields] RESPONSE code=${res.statusCode} body=${res.body}',
      );
    }
    if (!_okHttp(res.statusCode)) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null || !_apiOk(map)) {
        throw Exception(
          map?['message']?.toString() ?? 'Could not load category fields',
        );
      }
      final data = map['data'] ?? map['fields'];
      if (data is! List) return [];

      // New response shape (group-wise):
      // data: [ { group: "Basic", fields: [ ... ] }, ... ]
      // Old response shape:
      // data: [ { id:..., field_type:..., ... }, ... ]
      final out = <CategoryFieldModel>[];
      for (final row in data) {
        final m = _asJsonMap(row);
        if (m == null) continue;
        if (m['fields'] is List) {
          final groupName = (m['group'] ?? '').toString();
          final groupFields = m['fields'] as List;
          for (final f in groupFields) {
            final fm = _asJsonMap(f);
            if (fm == null) continue;
            final withGroup = <String, dynamic>{
              ...fm,
              if (groupName.isNotEmpty) 'group': groupName,
            };
            out.add(CategoryFieldModel.fromJson(withGroup));
          }
        } else {
          out.add(CategoryFieldModel.fromJson(m));
        }
      }
      if (kDebugMode) {
        debugPrint('[category-fields] parsed=${out.length}');
        for (final f in out) {
          debugPrint(
            '[category-fields] field id=${f.fieldId} label="${f.fieldLabel}" type=${f.fieldType} group="${f.groupName}" order=${f.ordering}',
          );
        }
      }
      return out;
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Invalid category fields response');
    }
  }

  /// GET /reel/get-popular-near-me — Bearer; optional `category_id`, `state`, `city`, `area`, `page`, `limit` query params.
  static Future<
    ({
      List<({String reelId, String title})> trendingNow,
      List<({String reelId, String title, String videoUrl, String imageUrl})>
      popularNearMe,
    })
  >
  getPopularNearMe(
    String userId, {
    String? categoryId,
    String? state,
    String? city,
    String? area,
    int page = 1,
    int limit = 10,
  }) async {
    final t = ApiClient.authToken?.trim();

    if (userId.isEmpty && (t == null || t.isEmpty)) {
      return (
        trendingNow: <({String reelId, String title})>[],
        popularNearMe:
            <
              ({String reelId, String title, String videoUrl, String imageUrl})
            >[],
      );
    }

    final qp = <String, String>{};

    final cat = (categoryId ?? '').trim();
    if (cat.isNotEmpty) qp['category_id'] = cat;

    final st = (state ?? '').trim();
    if (st.isNotEmpty) qp['state'] = st;

    final ct = (city ?? '').trim();
    if (ct.isNotEmpty) qp['city'] = ct;

    final ar = (area ?? '').trim();
    if (ar.isNotEmpty) qp['area'] = ar;

    if (page > 0) qp['page'] = '$page';
    if (limit > 0) qp['limit'] = '$limit';

    /// ================= REQUEST LOG =================
    debugPrint("========== GET POPULAR NEAR ME API ==========");
    debugPrint("URL : /reel/get-popular-near-me");
    debugPrint("Query Params : $qp");
    debugPrint("UserId : $userId");
    debugPrint("=============================================");

    /// =================================================

    final res = await ApiClient.get(
      '/reel/get-popular-near-me',
      queryParams: qp.isEmpty ? null : qp,
    );

    /// ================= RESPONSE LOG =================
    debugPrint("========== GET POPULAR NEAR ME RESPONSE ==========");
    debugPrint("Status Code : ${res.statusCode}");
    debugPrint("Response : ${res.body}");
    debugPrint("==================================================");

    /// =================================================

    if (!_okHttp(res.statusCode)) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }

    try {
      final map = _asJsonMap(jsonDecode(res.body));

      if (map == null || !_apiOk(map)) {
        throw Exception(
          map?['message']?.toString() ?? 'Could not fetch popular near me',
        );
      }

      Map<String, dynamic> root = map;
      final dataObj = _asJsonMap(map['data']);

      if (dataObj != null) {
        root = <String, dynamic>{...map, ...dataObj};
      }

      final trending = <({String reelId, String title})>[];
      final popular =
          <({String reelId, String title, String videoUrl, String imageUrl})>[];

      dynamic pickAny(Map<String, dynamic> m, List<String> keys) {
        for (final k in keys) {
          if (m.containsKey(k)) return m[k];
        }
        return null;
      }

      final directList = map['data'];

      if (directList is List) {
        for (final e in directList) {
          final row = _asJsonMap(e);
          if (row == null) continue;

          final id = (row['reel_id'] ?? row['id'] ?? row['reelId'] ?? '')
              .toString();

          if (id.isEmpty) continue;

          popular.add((
            reelId: id,
            title: (row['title'] ?? row['reel_title'] ?? row['reelTitle'] ?? '')
                .toString(),
            videoUrl: (row['video_url'] ?? row['videoUrl'] ?? '').toString(),
            imageUrl:
                (row['image'] ??
                        row['reel_thumb'] ??
                        row['thumb_url'] ??
                        row['thumbnail_url'] ??
                        row['reelThumb'] ??
                        '')
                    .toString(),
          ));
        }

        return (trendingNow: trending, popularNearMe: popular);
      }

      final container = dataObj ?? root;

      final tRaw =
          container['trending'] ??
          pickAny(container, const [
            'trendingnow',
            'trendingNow',
            'trending_now',
            'trending',
            'trending_list',
          ]);

      if (tRaw is List) {
        for (final e in tRaw) {
          final row = _asJsonMap(e);
          if (row == null) continue;

          final id = (row['reel_id'] ?? row['id'] ?? row['reelId'] ?? '')
              .toString();

          final title =
              (row['title'] ?? row['reel_title'] ?? row['reelTitle'] ?? '')
                  .toString();

          if (id.isEmpty) continue;

          trending.add((reelId: id, title: title));
        }
      }

      final pRaw =
          container['popular_near_you'] ??
          pickAny(container, const [
            'popularNearMe',
            'popular_near_me',
            'popularNearYou',
            'popular_near_you',
            'popular',
            'popular_list',
          ]);

      if (pRaw is List) {
        for (final e in pRaw) {
          final row = _asJsonMap(e);
          if (row == null) continue;

          final id = (row['reel_id'] ?? row['id'] ?? row['reelId'] ?? '')
              .toString();

          if (id.isEmpty) continue;

          popular.add((
            reelId: id,
            title: (row['title'] ?? row['reel_title'] ?? row['reelTitle'] ?? '')
                .toString(),
            videoUrl: (row['video_url'] ?? '').toString(),
            imageUrl:
                (row['image'] ??
                        row['reel_thumb'] ??
                        row['thumb_url'] ??
                        row['thumbnail_url'] ??
                        '')
                    .toString(),
          ));
        }
      }

      if ((trending.isEmpty && popular.isEmpty) && ar.isNotEmpty) {
        final fallbackArea = _areaFallbackToken(ar);
        if (fallbackArea.isNotEmpty &&
            fallbackArea.toLowerCase() != ar.toLowerCase()) {
          return getPopularNearMe(
            userId,
            categoryId: categoryId,
            state: state,
            city: city,
            area: fallbackArea,
            page: page,
            limit: limit,
          );
        }
      }

      return (trendingNow: trending, popularNearMe: popular);
    } catch (e) {
      debugPrint("Popular Near Me Parse Error : $e");

      if (e is Exception) rethrow;

      throw Exception('Invalid popular-near-me response');
    }
  }

  /// POST /reel/search-listings — JSON: `search_txt`, optional `state`, `city`, `area`, `category_id`, `page`, `limit`.
  static Future<List<ReelModel>> searchListings(
    String searchText, {
    String? state,
    String? city,
    String? area,
    String? categoryId,
    int page = 1,
    int limit = 20,
  }) async {
    final q = searchText.trim();
    final stateT = (state ?? '').trim();
    final cityT = (city ?? '').trim();
    final areaT = (area ?? '').trim();
    final catId = (categoryId ?? '').trim();

    if (q.isEmpty &&
        stateT.isEmpty &&
        cityT.isEmpty &&
        areaT.isEmpty &&
        catId.isEmpty) {
      return [];
    }

    final body = <String, dynamic>{'search_txt': q};

    if (stateT.isNotEmpty) body['state'] = stateT;
    if (cityT.isNotEmpty) body['city'] = cityT;
    if (areaT.isNotEmpty) body['area'] = areaT;

    if (catId.isNotEmpty) {
      final n = int.tryParse(catId);
      body['category_id'] = n ?? catId;
    }

    if (page > 0) body['page'] = page;
    if (limit > 0) body['limit'] = limit;

    /// ================= REQUEST LOG =================
    debugPrint("========== SEARCH LISTINGS API ==========");
    debugPrint("URL : /reel/search-listings");
    debugPrint("Request Body : ${jsonEncode(body)}");
    debugPrint("=========================================");

    /// ===============================================

    final res = await ApiClient.post('/reel/search-listings', body);

    /// ================= RESPONSE LOG =================
    debugPrint("========== SEARCH LISTINGS RESPONSE ==========");
    debugPrint("Status Code : ${res.statusCode}");
    debugPrint("Response : ${res.body}");
    debugPrint("==============================================");

    /// =================================================

    if (!_okHttp(res.statusCode)) return [];

    try {
      final map = _asJsonMap(jsonDecode(res.body));

      if (map == null) return [];

      final success = _apiOk(map);
      final data = map['data'];

      if (!success || data == null) return [];

      if (data is List) {
        final list = _mapList(data).map(ReelModel.fromJson).toList();
        if (list.isNotEmpty || areaT.isEmpty) return list;
        final fallbackArea = _areaFallbackToken(areaT);
        if (fallbackArea.isEmpty ||
            fallbackArea.toLowerCase() == areaT.toLowerCase()) {
          return list;
        }
        return searchListings(
          searchText,
          state: state,
          city: city,
          area: fallbackArea,
          categoryId: categoryId,
          page: page,
          limit: limit,
        );
      }

      if (data is Map) {
        final dm = _asJsonMap(data);
        if (dm == null) return [];
        final rawList =
            dm['reels'] ??
            dm['listings'] ??
            dm['results'] ??
            dm['data'] ??
            dm['list'];
        if (rawList is List) {
          final list = _mapList(rawList).map(ReelModel.fromJson).toList();
          if (list.isNotEmpty || areaT.isEmpty) return list;
          final fallbackArea = _areaFallbackToken(areaT);
          if (fallbackArea.isEmpty ||
              fallbackArea.toLowerCase() == areaT.toLowerCase()) {
            return list;
          }
          return searchListings(
            searchText,
            state: state,
            city: city,
            area: fallbackArea,
            categoryId: categoryId,
            page: page,
            limit: limit,
          );
        }
        return [];
      }

      return [];
    } catch (e) {
      debugPrint("Search Listings Parse Error : $e");
      return [];
    }
  }

  // /// GET /reel/get-popular-near-me — Bearer; optional `category_id`, `state`, `city`, `area`, `page`, `limit` query params.
  // static Future<
  //   ({
  //     List<({String reelId, String title})> trendingNow,
  //     List<({String reelId, String title, String videoUrl, String imageUrl})>
  //     popularNearMe,
  //   })
  // >
  // getPopularNearMe(
  //   String userId, {
  //   String? categoryId,
  //   String? state,
  //   String? city,
  //   String? area,
  //   int page = 1,
  //   int limit = 10,
  // }) async {
  //   final t = ApiClient.authToken?.trim();
  //   if (userId.isEmpty && (t == null || t.isEmpty)) {
  //     return (
  //       trendingNow: <({String reelId, String title})>[],
  //       popularNearMe:
  //           <
  //             ({String reelId, String title, String videoUrl, String imageUrl})
  //           >[],
  //     );
  //   }
  //   final qp = <String, String>{};
  //   final cat = (categoryId ?? '').trim();
  //   if (cat.isNotEmpty) qp['category_id'] = cat;
  //   final st = (state ?? '').trim();
  //   if (st.isNotEmpty) qp['state'] = st;
  //   final ct = (city ?? '').trim();
  //   if (ct.isNotEmpty) qp['city'] = ct;
  //   final ar = (area ?? '').trim();
  //   if (ar.isNotEmpty) qp['area'] = ar;
  //   if (page > 0) qp['page'] = '$page';
  //   if (limit > 0) qp['limit'] = '$limit';
  //   final res = await ApiClient.get(
  //     '/reel/get-popular-near-me',
  //     queryParams: qp.isEmpty ? null : qp,
  //   );

  //   if (!_okHttp(res.statusCode)) {
  //     throw Exception('HTTP ${res.statusCode}: ${res.body}');
  //   }
  //   try {
  //     final map = _asJsonMap(jsonDecode(res.body));
  //     if (map == null || !_apiOk(map)) {
  //       throw Exception(
  //         map?['message']?.toString() ?? 'Could not fetch popular near me',
  //       );
  //     }

  //     // Some responses:
  //     // - `{ trendingnow: [...], popularNearMe: [...] }`
  //     // - `{ data: { trendingnow: [...], popularNearMe: [...] } }`
  //     // - `{ data: [...] }` (popular list directly, per Postman screenshots)
  //     Map<String, dynamic> root = map;
  //     final dataObj = _asJsonMap(map['data']);
  //     if (dataObj != null) {
  //       root = <String, dynamic>{...map, ...dataObj};
  //     }

  //     final trending = <({String reelId, String title})>[];
  //     final popular =
  //         <({String reelId, String title, String videoUrl, String imageUrl})>[];

  //     dynamic pickAny(Map<String, dynamic> m, List<String> keys) {
  //       for (final k in keys) {
  //         if (m.containsKey(k)) return m[k];
  //       }
  //       return null;
  //     }

  //     // If `data` is already the list, treat it as popular list.
  //     final directList = map['data'];
  //     if (directList is List) {
  //       for (final e in directList) {
  //         final row = _asJsonMap(e);
  //         if (row == null) continue;
  //         final id = (row['reel_id'] ?? row['id'] ?? row['reelId'] ?? '')
  //             .toString();
  //         if (id.isEmpty) continue;
  //         popular.add((
  //           reelId: id,
  //           title: (row['title'] ?? row['reel_title'] ?? row['reelTitle'] ?? '')
  //               .toString(),
  //           videoUrl: (row['video_url'] ?? row['videoUrl'] ?? '').toString(),
  //           imageUrl:
  //               (row['image'] ??
  //                       row['reel_thumb'] ??
  //                       row['thumb_url'] ??
  //                       row['thumbnail_url'] ??
  //                       row['reelThumb'] ??
  //                       '')
  //                   .toString(),
  //         ));
  //       }
  //       return (trendingNow: trending, popularNearMe: popular);
  //     }

  //     // Newer response shape:
  //     // { data: { trending: [...], popular_near_you: [...] } }
  //     // Older shapes used trendingnow/trendingNow/trending_list keys.
  //     final container = dataObj ?? root;

  //     // Trending list may live at top-level or inside `data`.
  //     final tRaw =
  //         container['trending'] ??
  //         pickAny(container, const [
  //           'trendingnow',
  //           'trendingNow',
  //           'trending_now',
  //           'trending',
  //           'trending_list',
  //         ]);
  //     if (tRaw is List) {
  //       for (final e in tRaw) {
  //         final row = _asJsonMap(e);
  //         if (row == null) continue;
  //         final id = (row['reel_id'] ?? row['id'] ?? row['reelId'] ?? '')
  //             .toString();
  //         final title =
  //             (row['title'] ?? row['reel_title'] ?? row['reelTitle'] ?? '')
  //                 .toString();
  //         if (id.isEmpty) continue;
  //         trending.add((reelId: id, title: title));
  //       }
  //     }

  //     final pRaw =
  //         container['popular_near_you'] ??
  //         pickAny(container, const [
  //           'popularNearMe',
  //           'popular_near_me',
  //           'popularNearYou',
  //           'popular_near_you',
  //           'popular',
  //           'popular_list',
  //         ]);
  //     if (pRaw is List) {
  //       for (final e in pRaw) {
  //         final row = _asJsonMap(e);
  //         if (row == null) continue;
  //         final id = (row['reel_id'] ?? row['id'] ?? row['reelId'] ?? '')
  //             .toString();
  //         if (id.isEmpty) continue;
  //         popular.add((
  //           reelId: id,
  //           title: (row['title'] ?? row['reel_title'] ?? row['reelTitle'] ?? '')
  //               .toString(),
  //           videoUrl: (row['video_url'] ?? '').toString(),
  //           imageUrl:
  //               (row['image'] ??
  //                       row['reel_thumb'] ??
  //                       row['thumb_url'] ??
  //                       row['thumbnail_url'] ??
  //                       '')
  //                   .toString(),
  //         ));
  //       }
  //     }

  //     return (trendingNow: trending, popularNearMe: popular);
  //   } catch (e) {
  //     if (e is Exception) rethrow;
  //     throw Exception('Invalid popular-near-me response');
  //   }
  // }

  // /// POST /reel/search-listings — JSON: `search_txt`, optional `state`, `city`, `area`, `category_id`, `page`, `limit`.
  // static Future<List<ReelModel>> searchListings(
  //   String searchText, {
  //   String? state,
  //   String? city,
  //   String? area,
  //   String? categoryId,
  //   int page = 1,
  //   int limit = 20,
  // }) async {
  //   final q = searchText.trim();
  //   final stateT = (state ?? '').trim();
  //   final cityT = (city ?? '').trim();
  //   final areaT = (area ?? '').trim();
  //   final catId = (categoryId ?? '').trim();
  //   if (q.isEmpty && stateT.isEmpty && cityT.isEmpty && areaT.isEmpty && catId.isEmpty) {
  //     return [];
  //   }

  //   final body = <String, dynamic>{'search_txt': q};
  //   if (stateT.isNotEmpty) body['state'] = stateT;
  //   if (cityT.isNotEmpty) body['city'] = cityT;
  //   if (areaT.isNotEmpty) body['area'] = areaT;
  //   if (catId.isNotEmpty) {
  //     final n = int.tryParse(catId);
  //     body['category_id'] = n ?? catId;
  //   }
  //   if (page > 0) body['page'] = page;
  //   if (limit > 0) body['limit'] = limit;

  //   final res = await ApiClient.post('/reel/search-listings', body);
  //   if (!_okHttp(res.statusCode)) return [];
  //   try {
  //     final map = _asJsonMap(jsonDecode(res.body));
  //     if (map == null) return [];
  //     final success = _apiOk(map);
  //     final data = map['data'];
  //     if (!success || data == null) return [];
  //     return _mapList(data).map(ReelModel.fromJson).toList();
  //   } catch (_) {
  //     return [];
  //   }
  // }

  /// POST /get-inbox — body: user_id.
  /// Returns inbox list: user_id, full_name, profile_photo, email, last_message;
  /// optional reel_id, conversation_id when backend sends them.
  static Future<
    List<
      ({
        String userId,
        String fullName,
        String profilePhoto,
        String email,
        String lastMessage,
        int? reelId,
        int? conversationId,
      })
    >
  >
  getInbox(String userId) async {
    if (userId.isEmpty) return [];
    final uid = userId.trim();
    final uidNum = int.tryParse(uid);
    final body = <String, dynamic>{'user_id': uidNum ?? uid};
    final res = await ApiClient.post('/get-inbox', body);
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      if (!_apiOk(map)) return [];
      Object? raw = map['inbox'];
      if (raw is! List) {
        final d = map['data'];
        if (d is List) {
          raw = d;
        } else if (d is Map) {
          final inner = _asJsonMap(d);
          final alt =
              inner?['inbox'] ?? inner?['conversations'] ?? inner?['chats'];
          raw = alt is List ? alt : null;
        }
      }
      if (raw is! List) return [];
      final out =
          <
            ({
              String userId,
              String fullName,
              String profilePhoto,
              String email,
              String lastMessage,
              int? reelId,
              int? conversationId,
            })
          >[];
      for (final e in raw) {
        final row = _asJsonMap(e);
        if (row == null) continue;
        final id =
            (row['user_id'] ?? row['receiver_id'] ?? row['other_user_id'] ?? '')
                .toString();
        if (id.isEmpty) continue;
        final rid = int.tryParse((row['reel_id'] ?? '').toString());
        final cid = int.tryParse(
          (row['conversation_id'] ?? row['conversationId'] ?? '').toString(),
        );
        out.add((
          userId: id,
          fullName: (row['full_name'] ?? row['name'] ?? '').toString(),
          profilePhoto: (row['profile_photo'] ?? row['profile_image'] ?? '')
              .toString(),
          email: (row['email'] ?? '').toString(),
          lastMessage: (row['last_message'] ?? row['message'] ?? '').toString(),
          reelId: (rid != null && rid > 0) ? rid : null,
          conversationId: (cid != null && cid > 0) ? cid : null,
        ));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  /// GET /chat/conversations?page=1&limit=20 — Bearer.
  /// New inbox API (one conversation per reel/user).
  static Future<
    ({
      List<
        ({
          int conversationId,
          int reelId,
          String reelTitle,
          String reelThumb,
          int otherUserId,
          String otherUserName,
          String otherUserPhoto,
          String lastMessage,
          String lastMessageAt,
          int unreadCount,
          String createdDate,
        })
      >
      conversations,
      ChatPagination? pagination,
    })
  >
  getChatConversations({int page = 1, int limit = 20}) async {
    final qp = <String, String>{
      'page': page.toString(),
      'limit': limit.toString(),
    };
    const empty =
        <
          ({
            int conversationId,
            int reelId,
            String reelTitle,
            String reelThumb,
            int otherUserId,
            String otherUserName,
            String otherUserPhoto,
            String lastMessage,
            String lastMessageAt,
            int unreadCount,
            String createdDate,
          })
        >[];
    final res = await ApiClient.get('/chat/conversations', queryParams: qp);
    debugPrint('[ChatList] status=${res.statusCode} body=${res.body}');
    if (!_okHttp(res.statusCode)) {
      return (conversations: empty, pagination: null);
    }
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null || !_apiOk(map)) {
        return (conversations: empty, pagination: null);
      }
      final data = _asJsonMap(map['data']);
      if (data == null) return (conversations: empty, pagination: null);
      final listRaw = data['conversations'];
      final list = listRaw is List ? listRaw : const <Object?>[];

      int asInt(Object? v) => int.tryParse((v ?? '').toString()) ?? 0;
      String asStr(Object? v) => (v ?? '').toString();

      final out =
          <
            ({
              int conversationId,
              int reelId,
              String reelTitle,
              String reelThumb,
              int otherUserId,
              String otherUserName,
              String otherUserPhoto,
              String lastMessage,
              String lastMessageAt,
              int unreadCount,
              String createdDate,
            })
          >[];
      for (final row in list) {
        final m = _asJsonMap(row);
        if (m == null) continue;
        final reel = _asJsonMap(m['reel']);
        final other = _asJsonMap(m['other_user']);
        out.add((
          conversationId: asInt(m['id']),
          reelId: asInt(m['reel_id']),
          reelTitle: asStr(reel?['reel_title']),
          reelThumb: asStr(reel?['reel_thumb']),
          otherUserId: asInt(other?['id']),
          otherUserName: asStr(other?['full_name']),
          otherUserPhoto: asStr(other?['profile_photo']),
          lastMessage: asStr(m['last_message']),
          lastMessageAt: asStr(m['last_message_at']),
          unreadCount: asInt(m['unread_count']),
          createdDate: asStr(m['created_date']),
        ));
      }
      final pagRaw = _asJsonMap(data['pagination']);
      final pag = pagRaw != null ? ChatPagination.fromJson(pagRaw) : null;
      return (conversations: out, pagination: pag);
    } catch (_) {
      return (conversations: empty, pagination: null);
    }
  }

  /// POST /chat/start-conversation — JSON: reel_id, receiver_id.
  /// Returns the existing or newly created conversation record.
  /// On failure [message] is the server's reason (e.g. "You cannot start a
  /// conversation on your own reel"), or empty when there is none.
  static Future<({ChatConversation? conversation, String message})>
  startConversation({
    required int reelId,
    required int receiverId,
  }) async {
    const none = (conversation: null, message: '');
    if (reelId <= 0 || receiverId <= 0) return none;
    final res = await ApiClient.post('/chat/start-conversation', {
      'reel_id': reelId,
      'receiver_id': receiverId,
    });
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return none;
      final message = (map['message'] ?? '').toString().trim();
      if (!_okHttp(res.statusCode) || !_apiOk(map)) {
        return (conversation: null, message: message);
      }
      final dataRaw = map['data'];
      // Postman: data is a single object { id, reel_id, sender_id, receiver_id, ... }
      final asObject = _asJsonMap(dataRaw);
      if (asObject != null) {
        return (conversation: ChatConversation.fromJson(asObject), message: message);
      }
      if (dataRaw is List && dataRaw.isNotEmpty) {
        final row = _asJsonMap(dataRaw.first);
        return (
          conversation: row != null ? ChatConversation.fromJson(row) : null,
          message: message,
        );
      }
      return none;
    } catch (_) {
      return none;
    }
  }

  /// GET /chat/messages/{conversationId}?page=1&limit=10 — Bearer.
  static Future<({List<ChatMessage> messages, ChatPagination? pagination, String otherUserMobile})>
  getChatMessages({
    required int conversationId,
    int page = 1,
    int limit = 10,
  }) async {
    if (conversationId <= 0) {
      return (messages: const <ChatMessage>[], pagination: null, otherUserMobile: '');
    }
    final qp = <String, String>{
      'page': page.toString(),
      'limit': limit.toString(),
    };
    if (kDebugMode) {
      debugPrint(
        '[chat] GET /chat/messages/$conversationId page=$page limit=$limit',
      );
    }
    final res = await ApiClient.get(
      '/chat/messages/$conversationId',
      queryParams: qp,
    );
    debugPrint('[ChatDetail] conversationId=$conversationId status=${res.statusCode} body=${res.body}');
    if (!_okHttp(res.statusCode)) {
      if (kDebugMode) {
        debugPrint('[chat] messages http=${res.statusCode}');
        final body = res.body;
        if (body.isNotEmpty) {
          debugPrint(
            '[chat] messages body (truncated): ${body.length > 600 ? body.substring(0, 600) : body}',
          );
        }
      }
      return (messages: const <ChatMessage>[], pagination: null, otherUserMobile: '');
    }
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (messages: const <ChatMessage>[], pagination: null, otherUserMobile: '');
      }
      if (!_apiOk(map)) {
        return (messages: const <ChatMessage>[], pagination: null, otherUserMobile: '');
      }
      final data = _asJsonMap(map['data']);
      if (data == null) {
        return (messages: const <ChatMessage>[], pagination: null, otherUserMobile: '');
      }
      final otherUserMap = _asJsonMap(data['other_user']);
      final otherUserMobile = (otherUserMap?['mobile_no'] ?? '').toString().trim().replaceAll(RegExp(r'[^\d+]'), '');

      final msgsRaw = data['messages'];
      final msgsList = msgsRaw is List ? msgsRaw : const <Object?>[];
      final msgs = msgsList
          .map((e) {
            final m = _asJsonMap(e);
            return m != null ? ChatMessage.fromJson(m) : null;
          })
          .whereType<ChatMessage>()
          .toList(growable: false);
      final pagRaw = _asJsonMap(data['pagination']);
      final pag = pagRaw != null ? ChatPagination.fromJson(pagRaw) : null;
      if (kDebugMode) {
        debugPrint('[chat] messages parsed count=${msgs.length} otherUserMobile=$otherUserMobile');
        if (msgs.isNotEmpty) {
          final sample = msgs
              .take(8)
              .map(
                (m) =>
                    '{id:${m.id}, sender:${m.senderId}, conv:${m.conversationId}, read:${m.isRead}}',
              )
              .join(', ');
          debugPrint('[chat] messages sample: $sample');
        }
      }
      return (messages: msgs, pagination: pag, otherUserMobile: otherUserMobile);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[chat] messages parse error: $e');
        final body = res.body;
        if (body.isNotEmpty) {
          debugPrint(
            '[chat] messages body (truncated): ${body.length > 600 ? body.substring(0, 600) : body}',
          );
        }
      }
      return (messages: const <ChatMessage>[], pagination: null, otherUserMobile: '');
    }
  }

  static bool _responseBodyApiOk(String body) {
    try {
      final map = _asJsonMap(jsonDecode(body));
      return map != null && _apiOk(map);
    } catch (_) {
      return false;
    }
  }

  static ChatMessage? _parseSendChatResponseBody(String resBody) {
    Map<String, dynamic>? map;
    try {
      map = _asJsonMap(jsonDecode(resBody));
    } catch (_) {
      return null;
    }
    if (map == null || !_apiOk(map)) return null;

    ChatMessage? fromNormalized(Map<String, dynamic> src) {
      final n = Map<String, dynamic>.from(src);
      if (!n.containsKey('message') ||
          n['message'] == null ||
          n['message'] is Map) {
        final content = n['content'] ?? n['text'] ?? n['body'] ?? n['msg'];
        if (content != null) n['message'] = content.toString();
      }
      if (n['message'] is Map) return null;
      if (n['conversation_id'] == null && n['conversationId'] != null) {
        n['conversation_id'] = n['conversationId'];
      }
      if (n['sender_id'] == null && n['senderId'] != null) {
        n['sender_id'] = n['senderId'];
      }
      if ((n['created_date'] == null || n['created_date'].toString().isEmpty) &&
          n['created_at'] != null) {
        n['created_date'] = n['created_at'].toString();
      }
      try {
        return ChatMessage.fromJson(n);
      } catch (_) {
        return null;
      }
    }

    bool looksLikeChatRow(Map<String, dynamic> n) {
      if (n.containsKey('sender_id') || n.containsKey('senderId')) {
        return true;
      }
      final id = n['id'];
      if (id != null &&
          int.tryParse(id.toString()) != null &&
          int.parse(id.toString()) > 0) {
        return n.containsKey('message') ||
            n.containsKey('content') ||
            n.containsKey('text');
      }
      final msg = (n['message'] ?? n['content'] ?? n['text'] ?? '')
          .toString()
          .trim();
      if (msg.isNotEmpty &&
          (n.containsKey('conversation_id') ||
              n.containsKey('conversationId'))) {
        return true;
      }
      return false;
    }

    ChatMessage? tryMap(Map<String, dynamic>? row) {
      if (row == null || !looksLikeChatRow(row)) return null;
      return fromNormalized(row);
    }

    final data = map['data'];
    if (data is Map) {
      final dm = _asJsonMap(data)!;
      for (final key in ['message', 'chat_message', 'chatMessage', 'record']) {
        final nested = _asJsonMap(dm[key]);
        final p =
            tryMap(nested) ?? (nested != null ? fromNormalized(nested) : null);
        if (p != null && p.message.isNotEmpty) return p;
      }
      final p = tryMap(dm) ?? fromNormalized(dm);
      if (p != null && (p.message.isNotEmpty || p.id > 0)) return p;
    }
    if (data is List && data.isNotEmpty) {
      final row = _asJsonMap(data.first);
      final p = tryMap(row) ?? (row != null ? fromNormalized(row) : null);
      if (p != null) return p;
    }
    return tryMap(map) ?? fromNormalized(map);
  }

  static Future<ChatMessage?> _recoverSentMessageFromThread({
    required int conversationId,
    required String sentText,
  }) async {
    try {
      final res = await getChatMessages(
        conversationId: conversationId,
        page: 1,
        limit: 50,
      );
      final want = sentText.trim();
      for (var i = res.messages.length - 1; i >= 0; i--) {
        if (res.messages[i].message.trim() == want) {
          return res.messages[i];
        }
      }
      return res.messages.isNotEmpty ? res.messages.last : null;
    } catch (_) {
      return null;
    }
  }

  /// POST chat send — tries common paths/body shapes; refetches thread if API OK but body has no message row.
  static Future<ChatMessage?> sendChatMessage({
    required int conversationId,
    required String message,
    int? receiverId,
    int? reelId,
  }) async {
    final m = message.trim();
    if (conversationId <= 0 || m.isEmpty) return null;

    final attempts = <Map<String, dynamic>>[
      {'conversation_id': conversationId, 'message': m},
      {'conversationId': conversationId, 'message': m},
    ];
    if (receiverId != null && receiverId > 0) {
      attempts.add({
        'conversation_id': conversationId,
        'receiver_id': receiverId,
        'message': m,
      });
      attempts.add({
        'conversation_id': conversationId,
        'receiver_id': receiverId,
        'message': m,
        if (reelId != null && reelId > 0) 'reel_id': reelId,
      });
    } else if (reelId != null && reelId > 0) {
      attempts.add({
        'conversation_id': conversationId,
        'reel_id': reelId,
        'message': m,
      });
    }

    final paths = [
      '/chat/send-message',
      '/chat/sendMessage',
      '/chat/message',
      '/chat/messages',
    ];

    for (final path in paths) {
      for (final body in attempts) {
        final res = await ApiClient.post(path, body);
        if (res.statusCode == 404) break;
        if (!_okHttp(res.statusCode)) continue;

        final parsed = _parseSendChatResponseBody(res.body);
        if (parsed != null && (parsed.message.isNotEmpty || parsed.id > 0)) {
          return parsed;
        }
        if (_responseBodyApiOk(res.body)) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          var recovered = await _recoverSentMessageFromThread(
            conversationId: conversationId,
            sentText: m,
          );
          if (recovered == null) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
            recovered = await _recoverSentMessageFromThread(
              conversationId: conversationId,
              sentText: m,
            );
          }
          if (recovered != null) return recovered;
          return null;
        }
        continue;
      }
    }

    return null;
  }

  /// POST /get-templates — body: category_id (form). Template list for selected category.
  static Future<List<TemplateModel>> getTemplates(String categoryId) async {
    if (categoryId.isEmpty) return [];
    final idNum = int.tryParse(categoryId.trim());
    final res = await ApiClient.post('/get-templates', {
      'category_id': idNum ?? categoryId.trim(),
    });
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      final success = _apiOk(map);
      final data = map['data'];
      if (!success || data == null) return [];
      return _mapList(data).map(TemplateModel.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  /// GET /reel/my-listings — Bearer; query `status` (Postman: Active).
  static Future<List<ReelModel>> getMyListings(String userId) async {
    if (userId.isEmpty) return [];
    Future<List<ReelModel>> parse(http.Response res) async {
      if (!_okHttp(res.statusCode)) return [];
      try {
        final map = _asJsonMap(jsonDecode(res.body));
        if (map == null) return [];
        final success = _apiOk(map);
        final data = map['data'];
        if (!success || data == null) return [];
        List<Map<String, dynamic>> rows = const [];
        if (data is List) {
          rows = _mapList(data);
        } else if (data is Map) {
          final dm = _asJsonMap(data);
          final rawList =
              dm?['reels'] ?? dm?['listings'] ?? dm?['data'] ?? dm?['list'];
          rows = _mapList(rawList);
        }
        if (kDebugMode) {
          debugPrint('[my-listings] rows=${rows.length}');
          for (final r in rows) {
            final id = (r['id'] ?? r['reel_id'] ?? '').toString();
            final totalView = (r['total_view'] ?? '').toString();
            final viewCount = (r['view_count'] ?? '').toString();
            final viewCountCamel = (r['viewCount'] ?? '').toString();
            final totalViews = (r['total_views'] ?? r['totalViews'] ?? '')
                .toString();
            debugPrint(
              '[my-listings] reel=$id total_view=$totalView view_count=$viewCount viewCount=$viewCountCamel total_views=$totalViews',
            );
          }
        }
        return rows.map(ReelModel.fromJson).toList();
      } catch (_) {
        return [];
      }
    }

    // 1) Prefer server default (often returns all statuses).
    final resAll = await ApiClient.get('/reel/my-listings');
    final all = await parse(resAll);
    if (all.isNotEmpty) return all;

    // 2) Fallback: merge common status filters.
    final merged = <String, ReelModel>{};
    for (final status in const ['Active', 'Expired', 'Inactive', 'Pending']) {
      final res = await ApiClient.get(
        '/reel/my-listings',
        queryParams: {'status': status},
      );
      for (final r in await parse(res)) {
        merged[r.id] = r;
      }
    }
    return merged.values.toList();
  }

  /// POST /reel/delete-reel — JSON `{ reel_id }` (Bearer).
  static Future<({bool success, String message})> deleteReel({
    required int reelId,
  }) async {
    if (reelId <= 0) return (success: false, message: 'Invalid reel');
    final res = await ApiClient.post('/reel/delete-reel', {'reel_id': reelId});
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response');
      }
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /reel/repost-reel — Bearer. JSON `{ "reel_id": 69 }`
  static Future<({bool success, String message})> repostReel({
    required int reelId,
  }) async {
    if (reelId <= 0) return (success: false, message: 'Invalid reel');
    final res = await ApiClient.post('/reel/repost-reel', {'reel_id': reelId});
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response');
      }
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /reel/edit-reel — JSON body (Bearer).
  /// `fieldJson` shape: [{ field_id: 46, field_value: "Mobile" }, ...]
  static Future<({bool success, String message})> editReel({
    required int reelId,
    required String reelTitle,
    required String description,
    required String price,
    required String state,
    required String city,
    required String location,
    required List<Map<String, dynamic>> fieldJson,
  }) async {
    if (reelId <= 0) return (success: false, message: 'Invalid reel');
    final body = <String, dynamic>{
      'reel_id': reelId,
      'reel_title': reelTitle,
      'description': description,
      'price': price,
      'state': state,
      'city': city,
      'location': location,
      'field_json': fieldJson,
    };
    final res = await ApiClient.post('/reel/edit-reel', body);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response');
      }
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /reel/create-reel-manual — multipart: category_id, field_json, is_ai, video (Bearer).
  ///
  /// [fieldJson]: `[{ "field_id": 119, "field_value": "..." }, ...]`
  /// Optional [script]: JSON string (TTS alignment metadata for AI reels).
  static Future<({bool success, String message, String? reelId})> createReelManual({
    required String categoryId,
    required List<Map<String, dynamic>> fieldJson,
    required File video,
    required String languageId,
    int isAi = 0,
    String? script,
    String? reelTitle,
  }) async {
    if (categoryId.isEmpty) {
      return (success: false, message: 'Missing category', reelId: null);
    }
    if (fieldJson.isEmpty) {
      return (success: false, message: 'No category field values', reelId: null);
    }
    final lang = languageId.trim();
    if (lang.isEmpty) {
      return (success: false, message: 'Missing language', reelId: null);
    }
    final langNum = int.tryParse(lang);
    final fields = <String, String>{
      'category_id': categoryId,
      'field_json': jsonEncode(fieldJson),
      'is_ai': (isAi == 1) ? '1' : '0',
      'language_id': langNum != null ? '$langNum' : lang,
    };
    final trimmedScript = script?.trim();
    if (trimmedScript != null && trimmedScript.isNotEmpty) {
      fields['script'] = trimmedScript;
    }
    final title = reelTitle?.trim();
    if (title != null && title.isNotEmpty) fields['reel_title'] = title;
    final res = await ApiClient.postMultipart(
      '/reel/create-reel-manual',
      fields,
      fileKey: 'video',
      file: video,
    );
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        createReelLogApiResponse(
          isAi: isAi,
          statusCode: res.statusCode,
          success: false,
          message: 'Invalid JSON response',
          responseBody: res.body,
        );
        return (success: false, message: 'Invalid response', reelId: null);
      }
      final success = _apiOk(map) && _okHttp(res.statusCode);
      final message = (map['message'] ?? '').toString();
      createReelLogApiResponse(
        isAi: isAi,
        statusCode: res.statusCode,
        success: success,
        message: message,
        responseBody: success ? null : res.body,
      );
      String? reelId;
      if (success) {
        final data = map['data'];
        if (data != null) {
          if (data is Map) {
            final idVal = data['id'] ?? data['reel_id'] ?? data['insertId'] ?? data['reelId'];
            if (idVal != null) reelId = idVal.toString();
          } else if (data is String || data is int) {
            reelId = data.toString();
          }
        }
        if (reelId == null) {
          final idVal = map['id'] ?? map['reel_id'] ?? map['insertId'] ?? map['reelId'];
          if (idVal != null) reelId = idVal.toString();
        }
      }
      return (success: success, message: message, reelId: reelId);
    } catch (e, st) {
      createReelLogError(
        'create-reel-manual is_ai=$isAi HTTP ${res.statusCode}',
        e,
        st,
      );
      return (success: false, message: 'Something went wrong', reelId: null);
    }
  }

  /// GET /interaction/get-saved-listing — Bearer (Postman). Some older builds used POST with `user_id`.
  static Future<List<SavedListingModel>> getSavedListings(String userId) async {
    Future<List<SavedListingModel>> parse(http.Response res) async {
      if (!_okHttp(res.statusCode)) return [];
      try {
        final map = _asJsonMap(jsonDecode(res.body));
        if (map == null) return [];
        final success = _apiOk(map);
        final data = map['data'];
        if (!success || data == null) return [];
        List<Map<String, dynamic>> rows = const [];
        if (data is List) {
          rows = _mapList(data);
        } else if (data is Map) {
          final dm = _asJsonMap(data);
          final rawList =
              dm?['reels'] ?? dm?['listings'] ?? dm?['data'] ?? dm?['list'];
          rows = _mapList(rawList);
        }
        if (kDebugMode) {
          debugPrint('[saved-listings] rows=${rows.length}');
          for (final r in rows) {
            final id = (r['id'] ?? r['reel_id'] ?? '').toString();
            final reel = _asJsonMap(r['reel']);
            final totalView = (r['total_view'] ?? reel?['total_view'] ?? '')
                .toString();
            final viewCount = (r['view_count'] ?? reel?['view_count'] ?? '')
                .toString();
            final viewCountCamel = (r['viewCount'] ?? reel?['viewCount'] ?? '')
                .toString();
            final totalViews =
                (r['total_views'] ??
                        r['totalViews'] ??
                        reel?['total_views'] ??
                        reel?['totalViews'] ??
                        '')
                    .toString();
            debugPrint(
              '[saved-listings] reel=$id total_view=$totalView view_count=$viewCount viewCount=$viewCountCamel total_views=$totalViews',
            );
          }
        }
        return rows.map(SavedListingModel.fromJson).toList();
      } catch (_) {
        return [];
      }
    }

    // Primary: GET with Bearer (as per Postman).
    final resGet = await ApiClient.get('/interaction/get-saved-listing');
    final listGet = await parse(resGet);
    if (listGet.isNotEmpty) return listGet;

    // Fallback: POST with user_id (older).
    final uid = int.tryParse(userId);
    if (uid == null) return listGet;
    final resPost = await ApiClient.post('/interaction/get-saved-listing', {
      'user_id': uid,
    });
    return parse(resPost);
  }

  /// POST /interaction/save-list — JSON user_id, reel_id, is_save (Postman).
  static Future<({bool success, String message})> saveList(
    String userId,
    int reelId, {
    required bool isSave,
  }) async {
    final uidStr = userId.trim();
    if (uidStr.isEmpty) return (success: false, message: 'Invalid user');
    final uidNum = int.tryParse(uidStr);
    final body = <String, dynamic>{
      'user_id': uidNum ?? uidStr,
      'reel_id': reelId,
      // Save = 1, unsave = 0
      'is_save': isSave ? 1 : 0,
    };
    final res = await ApiClient.post('/interaction/save-list', body);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: '');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: '');
    }
  }

  /// POST /interaction/like-count — JSON (Postman).
  static Future<({bool success, String message})> likeCount(
    String userId,
    int reelId, {
    required bool isLike,
  }) async {
    final uid = int.tryParse(userId);
    if (uid == null) return (success: false, message: 'Invalid user');
    final res = await ApiClient.post('/interaction/like-count', {
      'user_id': uid,
      'reel_id': reelId,
      'is_like': isLike ? 1 : 0,
    });
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: '');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: '');
    }
  }

  /// POST /interaction/share-count — JSON `{ reel_id }` (Postman).
  static Future<({bool success, String message})> shareCount(int reelId) async {
    if (reelId <= 0) return (success: false, message: 'Invalid reel');
    final res = await ApiClient.post('/interaction/share-count', {
      'reel_id': reelId,
    });
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: '');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: '');
    }
  }

  /// POST /interaction/view-reel — JSON `{ reel_id }` (per reel_view API doc).
  static Future<({bool success, String message})> reelViewCount(
    int reelId, {
    String? userId,
  }) async {
    if (reelId <= 0) return (success: false, message: 'Invalid reel');

    final uidRaw = (userId ?? '').trim();
    final uidNum = int.tryParse(uidRaw);
    final paths = <String>[
      '/interaction/view-reel',
      '/interaction/reel-view',
      '/interaction/reel-view-count',
      '/interaction/view-count',
      '/reel/reel-view',
      '/reel/view-count',
      '/reel/reel-view-count',
    ];

    final postBodies = <Map<String, dynamic>>[
      <String, dynamic>{'reel_id': reelId},
      <String, dynamic>{
        'reel_id': reelId,
        if (uidRaw.isNotEmpty) 'user_id': uidNum ?? uidRaw,
      },
      <String, dynamic>{
        'reel_id': reelId,
        if (uidRaw.isNotEmpty) 'viewer_id': uidNum ?? uidRaw,
      },
      <String, dynamic>{
        'listing_id': reelId,
        if (uidRaw.isNotEmpty) 'user_id': uidNum ?? uidRaw,
      },
      <String, dynamic>{
        'id': reelId,
        if (uidRaw.isNotEmpty) 'user_id': uidNum ?? uidRaw,
      },
    ];

    ({bool success, String message}) parse(http.Response res) {
      if (!_okHttp(res.statusCode)) return (success: false, message: '');
      try {
        final map = _asJsonMap(jsonDecode(res.body));
        if (map == null) return (success: false, message: '');
        final ok = _apiOk(map);
        final msg = (map['message'] ?? '').toString();
        if (ok) return (success: true, message: msg);
      } catch (_) {}
      return (success: false, message: '');
    }

    for (final path in paths) {
      for (final body in postBodies) {
        if (kDebugMode) {
          debugPrint('[view-reel] REQUEST POST $path body=${jsonEncode(body)}');
        }
        final res = await ApiClient.post(path, body);
        if (kDebugMode) {
          debugPrint('[view-reel] RESPONSE POST $path code=${res.statusCode}');
          debugPrint('[view-reel] BODY POST $path ${res.body}');
        }
        if (res.statusCode == 404) continue;
        final parsed = parse(res);
        if (parsed.success) return parsed;
      }

      final qp = <String, String>{'reel_id': reelId.toString()};
      if (uidRaw.isNotEmpty) qp['user_id'] = uidRaw;
      if (kDebugMode) {
        debugPrint('[view-reel] REQUEST GET $path query=$qp');
      }
      final getRes = await ApiClient.get(path, queryParams: qp);
      if (kDebugMode) {
        debugPrint('[view-reel] RESPONSE GET $path code=${getRes.statusCode}');
        debugPrint('[view-reel] BODY GET $path ${getRes.body}');
      }
      if (getRes.statusCode == 404) continue;
      final parsedGet = parse(getRes);
      if (parsedGet.success) return parsedGet;
    }

    return (success: false, message: '');
  }

  /// POST /get-notification — body: user_id (form). Notifications for user.
  static Future<List<NotificationModel>> getNotifications(
    String userId, {
    int page = 1,
    int limit = 20,
  }) async {
    // Prefer new Bearer endpoints:
    // - GET /notification/get-notification
    // - GET /notification/unread-count
    // - POST /notification/mark-read
    //
    // Keep older fallback: POST /get-notification { user_id }
    final qp = <String, String>{
      'page': page.toString(),
      'limit': limit.toString(),
    };
    final resNew = await ApiClient.get(
      '/notification/get-notification',
      queryParams: qp,
    );
    if (_okHttp(resNew.statusCode)) {
      try {
        final map = _asJsonMap(jsonDecode(resNew.body));
        if (map != null && _apiOk(map)) {
          final data = _asJsonMap(map['data']);
          if (data != null) {
            final listRaw =
                data['notifications'] ?? data['data'] ?? data['list'];
            if (listRaw is List) {
              return _mapList(listRaw).map(NotificationModel.fromJson).toList();
            }
          } else if (map['data'] is List) {
            // Defensive: some servers return `data: [ ... ]`
            return _mapList(
              map['data'],
            ).map(NotificationModel.fromJson).toList();
          }
        }
      } catch (_) {
        // fall through to legacy
      }
    }

    // Legacy fallback.
    if (userId.isEmpty) return [];
    final uid = int.tryParse(userId);
    if (uid == null) return [];
    final res = await ApiClient.post('/get-notification', {'user_id': uid});
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      final success = _apiOk(map);
      final data = map['data'];
      if (!success || data == null) return [];
      return _mapList(data).map(NotificationModel.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  /// GET /notification/unread-count — Bearer. Returns count.
  static Future<int> getUnreadNotificationCount() async {
    final res = await ApiClient.get('/notification/unread-count');
    if (!_okHttp(res.statusCode)) return 0;
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null || !_apiOk(map)) return 0;
      final data = map['data'];
      if (data is Map) {
        final m = _asJsonMap(data)!;
        final raw = m['unread_count'] ?? m['count'] ?? m['unread'] ?? 0;
        return int.tryParse(raw.toString()) ?? 0;
      }
      final raw = map['unread_count'] ?? map['count'] ?? map['unread'] ?? 0;
      return int.tryParse(raw.toString()) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// POST /notification/mark-read — Bearer.
  /// - Single: { "notification_id": 1 }
  /// - All: { "mark_all": true }
  static Future<({bool success, String message})> markNotificationRead({
    int? notificationId,
    bool markAll = false,
  }) async {
    final body = <String, dynamic>{};
    if (markAll) {
      body['mark_all'] = true;
    } else if (notificationId != null && notificationId > 0) {
      body['notification_id'] = notificationId;
    } else {
      return (success: false, message: 'Invalid notification');
    }
    final res = await ApiClient.post('/notification/mark-read', body);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Invalid response');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// GET /reel/get-reels — optional `category_id` query (Postman).
  static Future<({List<ReelModel> reels, ChatPagination? pagination})> getReels(
    String categoryId, {
    String? userId,
    int page = 1,
    int limit = 5,
    String? priorityReelId,
  }) async {
    const empty = <ReelModel>[];
    final qp = <String, String>{};
    if (categoryId.trim().isNotEmpty) qp['category_id'] = categoryId.trim();
    qp['page'] = page.toString();
    qp['limit'] = limit.toString();
    if (priorityReelId != null && priorityReelId.trim().isNotEmpty) {
      qp['priority_reel_id'] = priorityReelId.trim();
    }
    final res = await ApiClient.get(
      '/reel/get-reels',
      queryParams: qp.isEmpty ? null : qp,
    );
    if (!_okHttp(res.statusCode)) return (reels: empty, pagination: null);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (reels: empty, pagination: null);
      final success = _apiOk(map);
      final data = map['data'];
      if (!success || data == null) return (reels: empty, pagination: null);

      // New response: { data: { reels: [...], pagination: {...} } }
      // Old response: { data: [ ... ] }
      List<dynamic> list = const [];
      ChatPagination? pag;
      if (data is Map) {
        final dm = _asJsonMap(data);
        final rawList = dm?['reels'] ?? dm?['data'] ?? dm?['list'];
        list = rawList is List ? rawList : const [];
        final pagRaw = _asJsonMap(dm?['pagination']);
        pag = pagRaw != null ? ChatPagination.fromJson(pagRaw) : null;
      } else if (data is List) {
        list = data;
      }
      final reels = _mapList(list).map(ReelModel.fromJson).toList();
      return (reels: reels, pagination: pag);
    } catch (_) {
      return (reels: empty, pagination: null);
    }
  }

  /// GET /reel/get-user-reels — query `user_id`, `page`, `limit`.
  static Future<({List<ReelModel> reels, ChatPagination? pagination})>
  getUserReels(String userId, {int page = 1, int limit = 10}) async {
    const empty = <ReelModel>[];
    final uid = userId.trim();
    if (uid.isEmpty) return (reels: empty, pagination: null);
    final qp = <String, String>{
      'user_id': uid,
      'page': page.toString(),
      'limit': limit.toString(),
    };
    final res = await ApiClient.get('/reel/get-user-reels', queryParams: qp);
    if (!_okHttp(res.statusCode)) return (reels: empty, pagination: null);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (reels: empty, pagination: null);
      final success = _apiOk(map);
      final data = map['data'];
      if (!success || data == null) return (reels: empty, pagination: null);

      List<dynamic> list = const [];
      ChatPagination? pag;
      if (data is Map) {
        final dm = _asJsonMap(data);
        final rawList = dm?['reels'] ?? dm?['data'] ?? dm?['list'];
        list = rawList is List ? rawList : const [];
        final pagRaw = _asJsonMap(dm?['pagination']);
        pag = pagRaw != null ? ChatPagination.fromJson(pagRaw) : null;
      } else if (data is List) {
        list = data;
      }
      final reels = _mapList(list).map(ReelModel.fromJson).toList();
      return (reels: reels, pagination: pag);
    } catch (_) {
      return (reels: empty, pagination: null);
    }
  }

  /// GET /reel/get-reel-detail — query `reel_id` and `user_id` (listing owner / receiver_id per Postman).
  static Future<ReelModel?> getReelDetail(
    String reelId, {
    String? userId,
  }) async {
    if (reelId.isEmpty) return null;
    final qp = <String, String>{'reel_id': reelId.trim()};
    final u = userId?.trim() ?? '';
    if (u.isNotEmpty) qp['user_id'] = u;
    final res = await ApiClient.get('/reel/get-reel-detail', queryParams: qp);
    if (!_okHttp(res.statusCode)) return null;
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return null;
      final success = _apiOk(map);
      if (!success) return null;
      final obj = _asJsonMap(map['data']);
      return obj != null ? ReelModel.fromJson(obj) : null;
    } catch (_) {
      return null;
    }
  }

  /// GET /category/get-categories — category list for home slider & create reel
  static Future<List<CategoryModel>> getCategories() async {
    final res = await ApiClient.get('/category/get-categories');
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      final success = _apiOk(map);
      final data = map['data'];
      if (!success || data == null) return [];
      return _mapList(data).map(CategoryModel.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  /// POST /get-subscriptions — body: user_id (form). Subscription plans list.
  static Future<List<SubscriptionPlan>> getSubscriptions(String userId) async {
    if (userId.isEmpty) return [];
    final uid = int.tryParse(userId);
    if (uid == null) return [];
    final res = await ApiClient.post('/get-subscriptions', {'user_id': uid});
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      final success = _apiOk(map);
      final data = map['data'];
      if (!success || data == null) return [];
      return _mapList(data).map(SubscriptionPlan.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  /// GET /plans/get-plans — query: plan_category (subscription/boost), optional reel_duration (int).
  static Future<GetPlansResponse?> getPlans({
    required String planCategory,
    int? reelDuration,
  }) async {
    final qp = <String, String>{'plan_category': planCategory.trim()};
    if (reelDuration != null && reelDuration > 0) {
      qp['reel_duration'] = reelDuration.toString();
    }
    final res = await ApiClient.get('/plans/get-plans', queryParams: qp);
    if (!_okHttp(res.statusCode)) return null;
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return null;
      if (!_apiOk(map)) return null;
      return GetPlansResponse.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  /// POST /plans/create-order — Razorpay order + key before checkout.
  static Future<RazorpayOrderSession> createRazorpayOrder({
    required int planId,
    required int amount,
    int? reelId,
  }) async {
    final body = <String, dynamic>{
      'plan_id': planId,
      'amount': amount,
    };
    if (reelId != null && reelId > 0) {
      body['reel_id'] = reelId;
    }

    // Keeps the last transport-level problem so a 404/HTML/offline failure is
    // reported as itself instead of a blank "could not start payment".
    RazorpayOrderSession? diagnostic;

    for (final path in const [
      '/plans/create-order',
      '/plans/create-razorpay-order',
    ]) {
      http.Response res;
      try {
        res = await ApiClient.post(path, body);
      } catch (e) {
        debugPrint('[CreateOrder] $path failed: $e');
        diagnostic = const RazorpayOrderSession(
          message: 'Could not reach the payment server. Check your connection.',
        );
        continue;
      }

      debugPrint('[CreateOrder] $path -> ${res.statusCode}');
      final session = _parseCreateOrderResponse(res);
      if (session == null) {
        // Not a JSON API response at all — usually a missing route on the server.
        diagnostic = RazorpayOrderSession(
          message:
              'Payment could not be started (server error ${res.statusCode}). '
              'Please try again later.',
        );
        continue;
      }
      if (session.hasValidOrderId ||
          session.hasValidKeyId ||
          session.message.isNotEmpty) {
        return session;
      }
    }
    return diagnostic ?? const RazorpayOrderSession();
  }

  /// Returns null when the body is not a JSON API response (HTML 404, gateway
  /// error page, …) so the caller can report the HTTP status instead.
  static RazorpayOrderSession? _parseCreateOrderResponse(http.Response res) {
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return null;
      final message = (map['message'] ?? '').toString();
      if (!_apiOk(map)) {
        return RazorpayOrderSession(message: message);
      }
      final data = _asJsonMap(map['data']) ?? map;
      final rawOrderId = (data['order_id'] ??
              data['razorpay_order_id'] ??
              data['id'] ??
              '')
          .toString()
          .trim();
      final orderId =
          rawOrderId.startsWith('order_') ? rawOrderId : null;
      final keyId = (data['key_id'] ??
              data['razorpay_key_id'] ??
              data['razorpay_key'] ??
              data['merchant_key'] ??
              data['key'] ??
              '')
          .toString()
          .trim();
      final amountRaw = data['amount'] ?? data['amount_paise'];
      final amountPaise = int.tryParse((amountRaw ?? '').toString());
      return RazorpayOrderSession(
        orderId: orderId,
        keyId: keyId.isNotEmpty ? keyId : null,
        amountPaise: (amountPaise != null && amountPaise > 0)
            ? amountPaise
            : null,
        message: message,
      );
    } catch (_) {
      return null;
    }
  }

  /// POST /plans/activate-subscription — JSON body after payment success.
  static Future<({bool success, String message})> activateSubscription({
    required int planId,
    required String? razorpayPaymentId,
    required String? razorpayOrderId,
    required int amount,
    int? reelId,
    String? razorpaySignature,
  }) async {
    final paymentId = (razorpayPaymentId ?? '').trim();
    final orderId = (razorpayOrderId ?? '').trim();
    final sig = (razorpaySignature ?? '').trim();
    if (paymentId.isEmpty || orderId.isEmpty || sig.isEmpty) {
      return (
        success: false,
        message: 'Payment details missing. Please try the payment again.',
      );
    }

    final body = <String, dynamic>{
      'plan_id': planId,
      'razorpay_payment_id': paymentId,
      'razorpay_order_id': orderId,
      'razorpay_signature': sig,
      'amount': amount,
    };
    if (reelId != null && reelId > 0) {
      body['reel_id'] = reelId;
    }
    final res = await ApiClient.post('/plans/activate-subscription', body);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: '');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: '');
    }
  }

  /// POST /plans/activate-subscription-apple — activate a plan bought through
  /// Apple In-App Purchase (iOS).
  ///
  /// [signedTransaction] is StoreKit 2's JWS. The backend must verify Apple's
  /// signature and take the product and transaction ids from the *verified*
  /// payload, not from these request fields — [productId], [transactionId]
  /// and [planId] are hints for logging and matching only. Activation must be
  /// idempotent per transaction id, because StoreKit redelivers a transaction
  /// until the app finishes it, and Restore Purchases resends old ones.
  ///
  /// A verified, unrevoked Apple transaction must always be accepted: if a
  /// boost arrives without [reelId] (the app was reinstalled before it was
  /// credited), record it as a boost credit on the account rather than fail —
  /// a failure keeps the transaction open, and StoreKit then refuses to sell
  /// that product to the user again.
  static Future<({bool success, String message})> activatePlanApple({
    required String signedTransaction,
    required String productId,
    String? transactionId,
    String? appAccountToken,
    int? planId,
    int? reelId,
  }) async {
    final jws = signedTransaction.trim();
    if (jws.isEmpty) {
      return (
        success: false,
        message: 'Purchase details missing. Please try again.',
      );
    }
    final body = <String, dynamic>{
      'signed_transaction': jws,
      'product_id': productId,
      if ((transactionId ?? '').isNotEmpty) 'transaction_id': transactionId,
      // Per-purchase UUID, also present (and signed) in the JWS payload as
      // appAccountToken — the backend should check the two match.
      if ((appAccountToken ?? '').isNotEmpty) 'app_account_token': appAccountToken,
      if (planId != null && planId > 0) 'plan_id': planId,
      if (reelId != null && reelId > 0) 'reel_id': reelId,
    };
    try {
      // IapService stops waiting after 30 s and retries later; bounding the
      // request too frees the transaction for that retry.
      final res = await ApiClient.post(
        '/plans/activate-subscription-apple',
        body,
        timeout: const Duration(seconds: 90),
      );
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: '');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: '');
    }
  }

  /// POST /plans/check-boost — the checks Razorpay's create-order runs before
  /// payment (active plan, matching reel length, own listing, not already
  /// boosted). Called before the App Store sheet so nobody pays Apple for a
  /// boost that cannot be applied.
  static Future<({bool success, String message})> checkBoost({
    required int planId,
    required int reelId,
  }) async {
    try {
      // The Boost button shows "Processing" until this answers.
      final res = await ApiClient.post('/plans/check-boost', {
        'plan_id': planId,
        'reel_id': reelId,
      }, timeout: const Duration(seconds: 30));
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Could not check this boost. Please try again.');
      }
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Could not check this boost. Please try again.');
    }
  }

  /// GET /plans/my-subscription — current subscription of logged-in user.
  static Future<MySubscription?> mySubscription() async {
    final res = await ApiClient.get('/plans/my-subscription');
    if (!_okHttp(res.statusCode)) return null;
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return null;
      if (!_apiOk(map)) return null;
      final data = _asJsonMap(map['data']);
      if (data == null) return null;
      return MySubscription.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  /// GET /plans/my-orders — subscription history (my orders).
  static Future<List<SubscriptionOrder>> myOrders() async {
    final res = await ApiClient.get('/plans/my-orders');
    if (!_okHttp(res.statusCode)) return [];
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return [];
      if (!_apiOk(map)) return [];
      final data = map['data'];
      if (data == null) return [];
      return _mapList(data).map(SubscriptionOrder.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  /// GET /user/get-states — Bearer (Postman).
  static Future<List<StateModel>> getStates(String userId) async {
    Future<List<StateModel>> parse(http.Response res) async {
      if (!_okHttp(res.statusCode)) return [];
      try {
        final map = _asJsonMap(jsonDecode(res.body));
        if (map == null) return [];
        final success = _apiOk(map);
        final data = map['data'];
        if (!success || data == null) return [];
        return _mapList(data).map(StateModel.fromJson).toList();
      } catch (_) {
        return [];
      }
    }

    // Some backends expect POST with empty body; keep GET first for older versions.
    final resGet = await ApiClient.get('/user/get-states');
    final listGet = await parse(resGet);
    if (listGet.isNotEmpty) return listGet;

    final resPost = await ApiClient.post('/user/get-states', {});
    return parse(resPost);
  }

  /// GET /user/get-cities — optional `state_id` query (Postman).
  static Future<List<CityModel>> getCities(String stateId) async {
    final sid = stateId.trim();

    Future<List<CityModel>> parse(http.Response res) async {
      if (!_okHttp(res.statusCode)) return [];
      try {
        final map = _asJsonMap(jsonDecode(res.body));
        if (map == null) return [];
        final success = _apiOk(map);
        final data = map['data'];
        if (!success || data == null) return [];
        return _mapList(data).map(CityModel.fromJson).toList();
      } catch (_) {
        return [];
      }
    }

    // Some backends use GET ?state_id=... while others expect POST {state_id: ...}.
    final qp = sid.isEmpty ? null : <String, String>{'state_id': sid};
    final resGet = await ApiClient.get('/user/get-cities', queryParams: qp);
    final listGet = await parse(resGet);
    if (listGet.isNotEmpty || sid.isEmpty) return listGet;

    final idNum = int.tryParse(sid);
    final resPost = await ApiClient.post('/user/get-cities', {
      'state_id': idNum ?? sid,
    });
    return parse(resPost);
  }

  /// POST /user/save-categories-preferences — Bearer.
  /// Body: { "category_ids": "4, 14" } (comma-separated string).
  static Future<({bool success, String message})> saveCategoriesPreferences({
    required List<String> categoryIds,
  }) async {
    final ids = categoryIds
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty && e.toLowerCase() != 'all')
        .toSet()
        .toList();
    final payload = <String, dynamic>{'category_ids': ids.join(', ')};
    final res = await ApiClient.post(
      '/user/save-categories-preferences',
      payload,
    );
    if (!_okHttp(res.statusCode)) {
      return (success: false, message: 'HTTP ${res.statusCode}');
    }
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Invalid response');
      final ok = _apiOk(map);
      final msg = (map['message'] ?? '').toString();
      return (success: ok, message: msg);
    } catch (_) {
      return (success: false, message: 'Invalid response');
    }
  }

  /// POST /auth/send-otp-forgotpwd — JSON (Postman).
  static Future<({bool success, String message, int? otp})>
  sendForgotPasswordOtp(String mobileNo) async {
    final res = await ApiClient.post('/auth/send-otp-forgotpwd', {
      'mobile_no': mobileNo,
    }, timeout: _authTimeout);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response', otp: null);
      }
      final success = _apiOk(map);
      final message = (map['message'] ?? '').toString();
      final rawOtp = map['otp'];
      int? otp;
      if (rawOtp is int) {
        otp = rawOtp;
      } else if (rawOtp != null) {
        otp = int.tryParse(rawOtp.toString());
      }
      return (success: success, message: message, otp: otp);
    } catch (_) {
      return (success: false, message: 'Something went wrong', otp: null);
    }
  }

  /// POST /auth/verify-otp-forgotpwd — JSON (Postman).
  /// [idToken] is the Firebase ID token proving the caller owns the number —
  /// the backend trusts that over the legacy `otp` field.
  static Future<({bool success, String message})> verifyForgotPasswordOtp({
    required String mobileNo,
    required String otp,
    String? idToken,
  }) async {
    final token = (idToken ?? '').trim();
    final res = await ApiClient.post('/auth/verify-otp-forgotpwd', {
      'mobile_no': mobileNo,
      'otp': otp,
      if (token.isNotEmpty) 'id_token': token,
    }, timeout: _authTimeout);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Something went wrong');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /auth/reset-password — JSON (Postman).
  static Future<({bool success, String message})> resetForgotPassword({
    required String mobileNo,
    required String newPassword,
    String? idToken,
  }) async {
    final token = (idToken ?? '').trim();
    final res = await ApiClient.post('/auth/reset-password', {
      'mobile_no': mobileNo,
      'new_password': newPassword,
      if (token.isNotEmpty) 'id_token': token,
    }, timeout: _authTimeout);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Something went wrong');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /auth/register — JSON body (Postman).
  static Future<({bool success, String message})> register({
    required String fullName,
    required String mobileNo,
    required String password,
    required String userType, // business | individual
    required String state,
    required String city,
    String businessName = '',
    String fcmToken = '',
    String? idToken,
  }) async {
    final ut = userType.trim().toLowerCase();
    if (ut != 'business' && ut != 'individual') {
      return (success: false, message: 'Invalid user type');
    }
    final st = state.trim();
    final ct = city.trim();
    if (st.isEmpty) return (success: false, message: 'State is required');
    if (ct.isEmpty) return (success: false, message: 'City is required');
    final bn = businessName.trim();
    if (ut == 'business' && bn.isEmpty) {
      return (success: false, message: 'Business name is required');
    }

    final token = fcmToken.trim();
    final res = await ApiClient.post('/auth/register', {
      'full_name': fullName,
      'mobile_no': mobileNo,
      'password': password,
      'user_type': ut,
      'state': st,
      'city': ct,
      if (ut == 'business') 'business_name': bn,
      if (token.isNotEmpty) 'fcm_token': token,
      // Proof the number was verified — the backend rejects registration
      // without it.
      if ((idToken ?? '').trim().isNotEmpty) 'id_token': idToken!.trim(),
    }, timeout: _authTimeout);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response');
      }
      final success = _apiOk(map);
      final message = (map['message'] ?? '').toString();
      if (success) {
        _applyAuthTokenFromAuthResponse(map);
      }
      return (success: success, message: message);
    } catch (e) {
      // Body wasn't JSON at all — usually a proxy error page. Report the
      // status so this is diagnosable instead of a blank failure.
      debugPrint('[Register] parse error (HTTP ${res.statusCode}): $e');
      return (
        success: false,
        message: 'Registration failed (server error ${res.statusCode}). '
            'Please try again.',
      );
    }
  }

  /// GET /user/get-profile — Bearer only (Postman). [userId] kept for call-site compat.
  static Future<({bool success, String message, UserModel? user})> getProfile(
    String userId,
  ) async {
    final res = await ApiClient.get('/user/get-profile');
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response', user: null);
      }
      final success = _apiOk(map);
      final message = (map['message'] ?? '').toString();
      UserModel? user;
      final data = _asJsonMap(map['data']);
      if (data != null) {
        user = UserModel.fromJson(data);
      }
      return (success: success, message: message, user: user);
    } catch (_) {
      return (success: false, message: 'Something went wrong', user: null);
    }
  }

  /// POST /user/update-profile — multipart (Postman): full_name, email, dob, gender, state, city, profile_photo.
  /// [mobileNo] optional extra field if backend supports it.
  static Future<({bool success, String message, UserModel? user})>
  updateProfile({
    required String userId,
    required String fullName,
    required String mobileNo,
    String email = '',
    String dob = '',
    String gender = '',
    String state = '',
    String city = '',
    String userType = '', // business | individual
    String businessName = '',
    File? profilePhoto,
  }) async {
    final st = state.trim();
    final ct = city.trim();
    String resolvedState = st;
    String resolvedCity = ct;

    // Keep existing state/city if caller didn't provide them.
    if (resolvedState.isEmpty || resolvedCity.isEmpty) {
      try {
        final prof = await getProfile(userId);
        final u = prof.user;
        if (u != null) {
          if (resolvedState.isEmpty) resolvedState = (u.state ?? '').trim();
          if (resolvedCity.isEmpty) resolvedCity = (u.city ?? '').trim();
        }
      } catch (_) {
        // Best-effort only; don't block profile update.
      }
    }

    final fields = <String, String>{
      'full_name': fullName,
      'email': email,
      'dob': dob,
      'gender': gender,
    };
    final ut = userType.trim().toLowerCase();
    if (ut.isNotEmpty) {
      fields['user_type'] = ut;
      final bn = businessName.trim();
      if (ut == 'business' && bn.isNotEmpty) {
        fields['business_name'] = bn;
      }
    }
    if (resolvedState.isNotEmpty) fields['state'] = resolvedState;
    if (resolvedCity.isNotEmpty) fields['city'] = resolvedCity;
    if (mobileNo.trim().isNotEmpty) {
      fields['mobile_no'] = mobileNo.trim();
    }
    final res = await ApiClient.postMultipart(
      '/user/update-profile',
      fields,
      fileKey: 'profile_photo',
      file: profilePhoto,
    );
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response', user: null);
      }
      final success = _apiOk(map);
      final message = (map['message'] ?? '').toString();
      UserModel? user;
      final data = _asJsonMap(map['data']);
      if (data != null) {
        final withId = Map<String, dynamic>.from(data)..['id'] = userId;
        user = UserModel.fromJson(withId);
      }
      return (success: success, message: message, user: user);
    } catch (_) {
      return (success: false, message: 'Something went wrong', user: null);
    }
  }

  /// POST /user/change-password — JSON (Postman).
  static Future<({bool success, String message})> changePassword({
    required String userId,
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final res = await ApiClient.post('/user/change-password', {
      'old_password': oldPassword,
      'new_password': newPassword,
      'confirm_password': confirmPassword,
    });
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Something went wrong');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /user/delete-account — empty JSON body, Bearer (Postman).
  static Future<({bool success, String message})> deleteAccount() async {
    final res = await ApiClient.post('/user/delete-account', {});
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) return (success: false, message: 'Something went wrong');
      return (success: _apiOk(map), message: (map['message'] ?? '').toString());
    } catch (_) {
      return (success: false, message: 'Something went wrong');
    }
  }

  /// POST /user/logout — empty JSON body (Postman).
  static Future<void> logout(String userId) async {
    try {
      await ApiClient.post('/user/logout', {});
    } catch (_) {}
  }

  /// POST /auth/login — JSON body (Postman). Returns user on success.
  static Future<({bool success, String message, UserModel? user})> login({
    required String mobileNo,
    required String password,
    String fcmToken = '',
  }) async {
    final token = fcmToken.trim();
    final res = await ApiClient.post('/auth/login', {
      'mobile_no': mobileNo,
      'password': password,
      if (token.isNotEmpty) 'fcm_token': token,
    }, timeout: _authTimeout);
    try {
      final map = _asJsonMap(jsonDecode(res.body));
      if (map == null) {
        return (success: false, message: 'Invalid response', user: null);
      }
      final success = _apiOk(map);
      final message = (map['message'] ?? '').toString();
      UserModel? user = _userFromAuthResponse(map);
      if (user == null) {
        _applyAuthTokenFromAuthResponse(map);
      }
      return (success: success, message: message, user: user);
    } catch (_) {
      return (success: false, message: 'Something went wrong', user: null);
    }
  }
}
