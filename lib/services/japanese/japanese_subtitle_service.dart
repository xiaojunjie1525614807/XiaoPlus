import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';

/// Loads, parses and aligns subtitle tracks used by the Japanese study mode.
abstract final class JapaneseSubtitleService {
  static bool isJapaneseSubtitle(Subtitle subtitle) {
    if (_langIsJapanese(subtitle.lan)) return true;
    final doc = (subtitle.lanDoc ?? '').toLowerCase();
    return doc.contains('日语') ||
        doc.contains('日文') ||
        doc.contains('日本語') ||
        doc.contains('japanese');
  }

  static bool isChineseSubtitle(Subtitle subtitle) {
    if (_langIsChinese(subtitle.lan)) return true;
    final doc = (subtitle.lanDoc ?? '').toLowerCase();
    return doc.contains('中文') ||
        doc.contains('汉语') ||
        doc.contains('漢語') ||
        doc.contains('chinese');
  }

  static bool _langIsJapanese(String lan) {
    final lang = lan.toLowerCase();
    final target = lang.startsWith('ai-') ? lang.substring(3) : lang;
    return target == 'ja' ||
        target == 'jp' ||
        target.startsWith('ja-') ||
        target.startsWith('ja_') ||
        target.startsWith('jp-') ||
        target.startsWith('jp_');
  }

  static bool _langIsChinese(String lan) {
    final lang = lan.toLowerCase();
    final target = lang.startsWith('ai-') ? lang.substring(3) : lang;
    return target.contains('zh') ||
        target.startsWith('chs') ||
        target.startsWith('cht');
  }

  /// Prefer a human-authored Japanese track, falling back to an AI track.
  static Subtitle? pickJapaneseSubtitle(Iterable<Subtitle> subtitles) {
    Subtitle? aiTrack;
    for (final subtitle in subtitles) {
      if (!isJapaneseSubtitle(subtitle)) continue;
      if (!subtitle.isAi) return subtitle;
      aiTrack ??= subtitle;
    }
    return aiTrack;
  }

  /// Prefers a human-authored Chinese track, falling back to an AI track.
  static Subtitle? pickChineseSubtitle(
    Iterable<Subtitle> subtitles, {
    Subtitle? exclude,
  }) {
    Subtitle? aiTrack;
    for (final subtitle in subtitles) {
      if (identical(subtitle, exclude) || !isChineseSubtitle(subtitle)) {
        continue;
      }
      if (!subtitle.isAi) return subtitle;
      aiTrack ??= subtitle;
    }
    return aiTrack;
  }

  static Future<List<JapaneseSubtitleCue>> loadCues(Subtitle subtitle) async {
    final Uint8List? bytes;
    if (subtitle is LocalSubtitle) {
      bytes = await File(subtitle.path).readAsBytes();
    } else {
      final url = subtitle.subtitleUrl;
      if (url == null || url.isEmpty) {
        throw const FormatException('字幕地址为空');
      }
      bytes = await SubtitleUtils.getSubtitle(url);
    }
    if (bytes == null) {
      throw const FormatException('字幕下载失败');
    }
    return parseCues(bytes);
  }

  static List<JapaneseSubtitleCue> parseCues(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    return parseDecodedCues(jsonDecode(text));
  }

  static List<JapaneseSubtitleCue> parseDecodedCues(Object? decoded) {
    final List<dynamic>? body;
    if (decoded is Map) {
      body = decoded['body'] as List<dynamic>?;
    } else if (decoded is List) {
      body = decoded;
    } else {
      body = null;
    }
    if (body == null) {
      throw const FormatException('无法解析字幕内容');
    }

    final cues = <JapaneseSubtitleCue>[];
    for (final item in body) {
      if (item is! Map) continue;
      var start = _toDuration(item['from']);
      var end = _toDuration(item['to']);
      final text = _cleanText(item['content']?.toString() ?? '');
      if (text.isEmpty) continue;
      if (end <= start) {
        end = start + const Duration(milliseconds: 200);
      }
      cues.add(JapaneseSubtitleCue(start: start, end: end, text: text));
    }
    cues.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.end.compareTo(b.end);
    });
    return cues;
  }

  static Duration _toDuration(Object? value) {
    final seconds = switch (value) {
      num value => value.toDouble(),
      String value => double.tryParse(value),
      _ => null,
    };
    if (seconds == null || !seconds.isFinite || seconds < 0) {
      return Duration.zero;
    }
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static String _cleanText(String text) => text
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Maps each source line index to the text of overlapping translation cues.
  ///
  /// Subtitle tracks are often split into slightly different intervals, so a
  /// pure index match is not reliable. A short one-second grace distance is
  /// used when tracks do not overlap at all.
  static Map<int, String> alignTranslations({
    required List<JapaneseSubtitleCue> source,
    List<JapaneseSubtitleCue>? translation,
  }) {
    if (translation == null || translation.isEmpty) return const {};
    final target = [...translation]..sort((a, b) => a.start.compareTo(b.start));
    final result = <int, String>{};

    for (var i = 0; i < source.length; i++) {
      final line = source[i];
      final overlaps = <JapaneseSubtitleCue>[];
      for (final cue in target) {
        if (cue.end <= line.start) continue;
        if (cue.start >= line.end) break;
        overlaps.add(cue);
      }
      if (overlaps.isNotEmpty) {
        final text = overlaps.map((cue) => cue.text).join().trim();
        if (text.isNotEmpty) {
          result[i] = text;
          continue;
        }
      }

      JapaneseSubtitleCue? nearest;
      var nearestDistance = const Duration(seconds: 1);
      for (final cue in target) {
        final distance = _gapBetween(line, cue);
        if (distance < nearestDistance) {
          nearestDistance = distance;
          nearest = cue;
        }
      }
      if (nearest != null) {
        result[i] = nearest.text;
      }
    }
    return result;
  }

  static Duration _gapBetween(
    JapaneseSubtitleCue a,
    JapaneseSubtitleCue b,
  ) {
    if (a.end <= b.start) return b.start - a.end;
    if (b.end <= a.start) return a.start - b.end;
    return Duration.zero;
  }

  /// Returns the last line that has started at [position], or -1 before the
  /// first line.
  static int lineIndexAt(List<JapaneseStudyLine> lines, Duration position) {
    var index = -1;
    for (var i = 0; i < lines.length; i++) {
      if (position < lines[i].start) break;
      index = i;
    }
    return index;
  }
}
