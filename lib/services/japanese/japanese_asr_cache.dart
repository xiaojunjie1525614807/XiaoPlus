import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

/// Stores AI-recognized Japanese cues locally so a video only needs to be
/// transcribed once.
abstract final class JapaneseAsrCache {
  static const String _folder = 'japanese_study/asr';

  static String _directoryPath() => path.join(appSupportDirPath, _folder);

  static String _filePath(String key) =>
      path.join(_directoryPath(), '${_safeKey(key)}.json');

  static String _safeKey(String key) =>
      key.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');

  static Future<bool> contains(String key) async {
    try {
      return File(_filePath(key)).existsSync();
    } catch (_) {
      return false;
    }
  }

  static Future<List<JapaneseSubtitleCue>?> load(String key) async {
    try {
      final file = File(_filePath(key));
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      final rawCues = decoded is Map ? decoded['cues'] : decoded;
      if (rawCues is! List) return null;

      final cues = <JapaneseSubtitleCue>[];
      for (final item in rawCues) {
        if (item is! Map) continue;
        final start = _toDuration(item['start']);
        final end = _toDuration(item['end']);
        final text = item['text']?.toString().trim() ?? '';
        if (text.isEmpty || end <= start) continue;
        cues.add(JapaneseSubtitleCue(start: start, end: end, text: text));
      }
      cues.sort((a, b) => a.start.compareTo(b.start));
      return cues;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save({
    required String key,
    required List<JapaneseSubtitleCue> cues,
    required String model,
  }) async {
    final file = File(_filePath(key));
    await file.parent.create(recursive: true);
    final payload = <String, Object?>{
      'version': 1,
      'model': model,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'cues': [
        for (final cue in cues)
          <String, Object?>{
            'start': cue.start.inMilliseconds,
            'end': cue.end.inMilliseconds,
            'text': cue.text,
          },
      ],
    };
    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  static Future<int> clearAll() async {
    final directory = Directory(_directoryPath());
    if (!directory.existsSync()) return 0;
    var count = 0;
    for (final entity in directory.listSync()) {
      if (entity is File) count++;
    }
    await directory.delete(recursive: true);
    return count;
  }

  static Duration _toDuration(Object? value) {
    final milliseconds = switch (value) {
      num value => value.toDouble(),
      String value => double.tryParse(value),
      _ => null,
    };
    if (milliseconds == null || !milliseconds.isFinite) {
      return Duration.zero;
    }
    return Duration(milliseconds: milliseconds.round());
  }
}
