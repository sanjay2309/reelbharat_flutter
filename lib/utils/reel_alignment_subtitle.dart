import 'dart:convert';

import 'package:flutter/material.dart';

/// White outline under black subtitle text (listing detail + home feed).
const List<Shadow> kReelSubtitleWhiteOutline = [
  Shadow(offset: Offset(-1.2, -1.2), blurRadius: 0, color: Colors.white),
  Shadow(offset: Offset(1.2, -1.2), blurRadius: 0, color: Colors.white),
  Shadow(offset: Offset(1.2, 1.2), blurRadius: 0, color: Colors.white),
  Shadow(offset: Offset(-1.2, 1.2), blurRadius: 0, color: Colors.white),
  Shadow(offset: Offset(0, -1.2), blurRadius: 0, color: Colors.white),
  Shadow(offset: Offset(0, 1.2), blurRadius: 0, color: Colors.white),
  Shadow(offset: Offset(-1.2, 0), blurRadius: 0, color: Colors.white),
  Shadow(offset: Offset(1.2, 0), blurRadius: 0, color: Colors.white),
];

/// ElevenLabs alignment → **word-by-word** reveal (whole word appears at speech start),
/// grouped into pause-separated chunks so long reels stay readable.
class ReelAlignmentSubtitle {
  ReelAlignmentSubtitle._(
    this._chars,
    this._starts,
    this._chunks,
  );

  final List<String> _chars;
  final List<double> _starts;
  /// Character index ranges `[from, to)` into [_chars] / [_starts].
  final List<({int from, int to})> _chunks;

  static ReelAlignmentSubtitle? tryParse(String? scriptJson) {
    if (scriptJson == null || scriptJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(scriptJson);
      if (decoded is! Map) return null;
      return tryParseMap(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  static ReelAlignmentSubtitle? tryParseMap(Map<String, dynamic> root) {
    Map<String, dynamic> map = root;
    final nested = root['alignment'];
    if (nested is Map) {
      map = Map<String, dynamic>.from(nested);
    }
    final chars = map['characters'];
    final starts = map['character_start_times_seconds'];
    final ends = map['character_end_times_seconds'];
    if (chars is! List || starts is! List || ends is! List) return null;
    if (chars.isEmpty || chars.length != starts.length || chars.length != ends.length) {
      return null;
    }
    final outChars = <String>[];
    final outS = <double>[];
    final outE = <double>[];
    for (var i = 0; i < chars.length; i++) {
      final c = (chars[i] ?? '').toString();
      final ds = _asDouble(starts[i]);
      final de = _asDouble(ends[i]);
      if (ds == null || de == null) continue;
      outChars.add(c);
      outS.add(ds);
      outE.add(de);
    }
    if (outChars.isEmpty) return null;
    final chunks = _buildChunkRanges(outChars, outS, outE);
    if (chunks.isEmpty) return null;
    return ReelAlignmentSubtitle._(outChars, outS, chunks);
  }

  /// Shifts every `character_start_times_seconds` / `character_end_times_seconds`
  /// entry by [offsetSec] (e.g. hook intro length) so subtitles match final video.
  ///
  /// [scriptJson] is the flat ElevenLabs `alignment` object JSON uploaded as `script`.
  /// Returns [scriptJson] unchanged when [offsetSec] <= 0 or parsing fails.
  static String? shiftAlignmentPayloadSeconds(
    String? scriptJson,
    double offsetSec,
  ) {
    if (scriptJson == null || scriptJson.trim().isEmpty) return scriptJson;
    if (offsetSec <= 0) return scriptJson;
    try {
      final decoded = jsonDecode(scriptJson);
      if (decoded is! Map) return scriptJson;
      final root = Map<String, dynamic>.from(decoded);

      final bool nested;
      final Map<String, dynamic> map;
      if (root['alignment'] is Map) {
        nested = true;
        map = Map<String, dynamic>.from(root['alignment'] as Map);
      } else {
        nested = false;
        map = root;
      }

      final starts = map['character_start_times_seconds'];
      final ends = map['character_end_times_seconds'];
      if (starts is! List || ends is! List || starts.length != ends.length) {
        return scriptJson;
      }

      map['character_start_times_seconds'] = <double>[
        for (final v in starts) (_asDouble(v) ?? 0) + offsetSec,
      ];
      map['character_end_times_seconds'] = <double>[
        for (final v in ends) (_asDouble(v) ?? 0) + offsetSec,
      ];

      if (nested) {
        root['alignment'] = map;
        return jsonEncode(root);
      }
      return jsonEncode(map);
    } catch (_) {
      return scriptJson;
    }
  }

  static double? _asDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  /// Words revealed up to [t] (current chunk only; next chunk after a pause).
  String textAtSeconds(double t) {
    if (t.isNaN || t < 0 || _chunks.isEmpty) return '';
    if (t < _starts[_chunks.first.from]) return '';
    for (var i = 0; i < _chunks.length; i++) {
      final ch = _chunks[i];
      final nextStart =
          i + 1 < _chunks.length ? _starts[_chunks[i + 1].from] : double.infinity;
      if (t >= _starts[ch.from] && t < nextStart) {
        return _revealWordsInRange(ch.from, ch.to, t).trimRight();
      }
    }
    final last = _chunks.last;
    return _revealWordsInRange(last.from, last.to, t).trimRight();
  }

  /// Same word timing as [textAtSeconds], but keeps only the last [maxWords]
  /// so the caption stays on one line (rolling tail — new words still appear on sync).
  String tailTextAtSeconds(double t, {int maxWords = 8}) {
    final full = textAtSeconds(t).trim();
    if (full.isEmpty) return '';
    if (maxWords <= 0) return full;
    final words = full
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList(growable: false);
    if (words.length <= maxWords) return full;
    return words.sublist(words.length - maxWords).join(' ');
  }

  /// Shows the **full text of the current chunk** as soon as that chunk's
  /// start time is reached, then clears when the next chunk starts.
  /// This gives a clean "sentence appears → clears → next sentence" feel.
  String fullChunkAtSeconds(double t) {
    if (t.isNaN || t < 0 || _chunks.isEmpty) return '';
    if (t < _starts[_chunks.first.from]) return '';
    for (var i = 0; i < _chunks.length; i++) {
      final ch = _chunks[i];
      final nextStart = i + 1 < _chunks.length
          ? _starts[_chunks[i + 1].from]
          : double.infinity;
      if (t >= _starts[ch.from] && t < nextStart) {
        return _fullTextInRange(ch.from, ch.to).trim();
      }
    }
    final last = _chunks.last;
    return _fullTextInRange(last.from, last.to).trim();
  }

  String _fullTextInRange(int from, int toEx) {
    final buf = StringBuffer();
    for (var i = from; i < toEx; i++) {
      buf.write(_chars[i]);
    }
    return buf.toString();
  }

  /// Whole word appears once the **first** character of that word has `start <= t`;
  /// whitespace runs use the same rule so spacing follows naturally.
  String _revealWordsInRange(int from, int toEx, double t) {
    final buf = StringBuffer();
    var i = from;
    while (i < toEx) {
      if (_chars[i] == ' ') {
        var j = i;
        while (j < toEx && _chars[j] == ' ') {
          j++;
        }
        if (_starts[i] <= t) {
          for (var k = i; k < j; k++) {
            buf.write(_chars[k]);
          }
        } else {
          break;
        }
        i = j;
      } else {
        var j = i;
        while (j < toEx && _chars[j] != ' ') {
          j++;
        }
        if (_starts[i] <= t) {
          for (var k = i; k < j; k++) {
            buf.write(_chars[k]);
          }
        } else {
          break;
        }
        i = j;
      }
    }
    return buf.toString();
  }

  static List<({int from, int to})> _buildChunkRanges(
    List<String> chars,
    List<double> starts,
    List<double> ends,
  ) {
    const pauseGap = 0.42;
    const maxChunkChars = 72;

    final rawRanges = <({int a, int b})>[];
    var seg0 = 0;
    for (var i = 1; i <= chars.length; i++) {
      final atEnd = i == chars.length;
      var breakHere = atEnd;
      if (!atEnd) {
        final gap = starts[i] - ends[i - 1];
        if (gap > pauseGap) breakHere = true;
      }
      if (breakHere) {
        if (i > seg0) rawRanges.add((a: seg0, b: i));
        seg0 = i;
      }
    }

    final out = <({int from, int to})>[];
    for (final r in rawRanges) {
      _emitSplitChunkRanges(out, chars, r.a, r.b, maxChunkChars);
    }
    return out;
  }

  static void _emitSplitChunkRanges(
    List<({int from, int to})> out,
    List<String> chars,
    int from,
    int toExclusive,
    int maxChunkChars,
  ) {
    var a = from;
    while (a < toExclusive) {
      if (toExclusive - a <= maxChunkChars) {
        out.add((from: a, to: toExclusive));
        return;
      }
      var split = (a + maxChunkChars).clamp(a + 1, toExclusive);
      var s = split;
      while (s > a + 24 && chars[s - 1] != ' ') {
        s--;
      }
      if (s <= a + 24) {
        s = split;
      }
      out.add((from: a, to: s));
      a = s;
    }
  }
}
