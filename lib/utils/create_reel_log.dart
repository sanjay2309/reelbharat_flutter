import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/api/api_constants.dart';

/// **Request logs only:** console માં `RB_CREATE_REEL_REQ` search કરો.
const String kCreateReelReqFilter = 'RB_CREATE_REEL_REQ';

/// Response / error (failure only by default): `RB_CREATE_REEL_RES`
const String kCreateReelResFilter = 'RB_CREATE_REEL_RES';

/// One [print] block — debugPrint throttle થી request logs ખોવાતા નથી.
void _emitReq(String text) {
  if (!kDebugMode) return;
  print('\n$text\n');
  developer.log(text, name: kCreateReelReqFilter);
}

void createReelLogUploadStart({
  required String flow,
  required String categoryId,
  required String categoryName,
  required List<Map<String, dynamic>> fieldJson,
  required String videoPath,
  String? languageId,
  int isAi = 0,
  int? scriptChars,
}) {
  if (!kDebugMode) return;
  final encoded = jsonEncode(fieldJson);
  final buf = StringBuffer()
    ..writeln('━━━━━━━━━━━━━━━━ $kCreateReelReqFilter ━━━━━━━━━━━━━━━━')
    ..writeln('▶ APP · UPLOAD START · $flow')
    ..writeln('category_id: $categoryId')
    ..writeln('category_name: $categoryName')
    ..writeln('language_id: ${languageId ?? ''}')
    ..writeln('is_ai: $isAi')
    ..writeln('field_count: ${fieldJson.length}')
    ..writeln('video: $videoPath')
    ..writeln('script_chars: ${scriptChars ?? 0}')
    ..writeln('field_json (array):')
    ..writeln(encoded);
  _emitReq(buf.toString());
}

/// Exact multipart body sent on the wire (logged in [ApiClient] right before send).
void createReelLogHttpMultipartRequest({
  required String path,
  required Map<String, String> fields,
  String? fileKey,
  File? file,
  int? fileBytes,
}) {
  if (!kDebugMode) return;
  final url = '${ApiConstants.baseUrl}$path';
  final buf = StringBuffer()
    ..writeln('━━━━━━━━━━━━━━━━ $kCreateReelReqFilter ━━━━━━━━━━━━━━━━')
    ..writeln('▶ HTTP · MULTIPART REQUEST (outgoing)')
    ..writeln('POST $url')
    ..writeln('Content-Type: multipart/form-data')
    ..writeln('Authorization: Bearer <jwt-from-login>')
    ..writeln('')
    ..writeln('--- form fields ---');

  for (final e in fields.entries) {
    if (e.key == 'script' && e.value.length > 400) {
      buf.writeln(
        '${e.key}: ${e.value.substring(0, 400)}… (${e.value.length} chars)',
      );
    } else {
      buf.writeln('${e.key}: ${e.value}');
    }
  }

  if (fileKey != null && file != null) {
    buf
      ..writeln('')
      ..writeln('--- file ---')
      ..writeln('$fileKey: ${file.path}')
      ..writeln('file_bytes: ${fileBytes ?? '?'}');
  }

  buf
    ..writeln('')
    ..writeln('--- curl (Postman) ---')
    ..writeln(_curlForCreateReel(url: url, fields: fields, videoPath: file?.path));

  _emitReq(buf.toString());
}

String _curlForCreateReel({
  required String url,
  required Map<String, String> fields,
  String? videoPath,
}) {
  final lines = <String>[
    "curl --location --request POST '$url' \\",
    "  --header 'Authorization: Bearer YOUR_JWT' \\",
  ];
  for (final e in fields.entries) {
    final escaped = e.value
        .replaceAll('\\', r'\\')
        .replaceAll('"', r'\"');
    lines.add("  --form '${e.key}=\"$escaped\"' \\");
  }
  if (videoPath != null && videoPath.isNotEmpty) {
  lines.add("  --form 'video=@\"$videoPath\"'");
  } else {
    if (lines.isNotEmpty) {
      final last = lines.removeLast();
      lines.add(last.replaceAll(RegExp(r' \\$'), ''));
    }
  }
  return lines.join('\n');
}

void createReelLogApiResponse({
  required int isAi,
  required int statusCode,
  required bool success,
  required String message,
  String? responseBody,
}) {
  if (!kDebugMode) return;
  // Success response ઘણી વાર console ભરે — ફક્ત fail/error.
  if (success) return;

  final buf = StringBuffer()
    ..writeln('━━━━━━━━━━━━━━━━ $kCreateReelResFilter ━━━━━━━━━━━━━━━━')
    ..writeln('▶ HTTP · RESPONSE · FAIL · HTTP $statusCode')
    ..writeln('is_ai: $isAi')
    ..writeln('message: ${message.isEmpty ? '(empty)' : message}');
  if (responseBody != null && responseBody.trim().isNotEmpty) {
    final b = responseBody.trim();
    buf.writeln(
      b.length <= 1200 ? 'body: $b' : 'body: ${b.substring(0, 1200)}…',
    );
  }
  print('\n${buf.toString()}\n');
  developer.log(buf.toString(), name: kCreateReelResFilter);
}

void createReelLogError(String context, Object error, [StackTrace? stackTrace]) {
  if (!kDebugMode) return;
  final buf = StringBuffer()
    ..writeln('━━━━━━━━━━━━━━━━ $kCreateReelResFilter ━━━━━━━━━━━━━━━━')
    ..writeln('▶ ERROR · $context')
    ..writeln('$error');
  if (stackTrace != null) {
    buf.writeln(stackTrace);
  }
  print('\n${buf.toString()}\n');
  developer.log(buf.toString(), name: kCreateReelResFilter, error: error);
}
