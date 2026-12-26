import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

/// Caches DeepSeek sentence boundaries (punctuated text) for long ASR cues.
abstract final class JapaneseStudyPunctuationCache {
  static const String _folder = 'japanese_study/punctuation';
  static const int _schemaVersion = 1;

  static String cacheKey({
    required List<JapaneseSubtitleCue> cues,
    required String model,
    required bool correctErrors,
  }) {
    final source = sha256
        .convert(utf8.encode(jsonEncode(cues.map((cue) => cue.text).toList())))
        .toString();
    final payload =
        '$_schemaVersion\n'
        '${JapaneseDeepSeekConfig.segmentationPromptVersion}\n'
        '$model\n'
        '$correctErrors\n'
        '$source';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  static Future<Map<int, String>?> load(String key) async {
    try {
      final file = File(_filePath(key));
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      final rawItems = decoded['items'];
      if (rawItems is! List) return null;
      final result = <int, String>{};
      for (final item in rawItems) {
        if (item is! Map) continue;
        final rawId = item['id'];
        final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
        final text = item['text']?.toString().trim() ?? '';
        if (id != null && text.isNotEmpty) result[id] = text;
      }
      return result.isEmpty ? null : result;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save({
    required String key,
    required String model,
    required Map<int, String> punctuations,
  }) async {
    final file = File(_filePath(key));
    await file.parent.create(recursive: true);
    final ids = punctuations.keys.toList()..sort();
    final payload = <String, Object?>{
      'version': _schemaVersion,
      'promptVersion': JapaneseDeepSeekConfig.segmentationPromptVersion,
      'model': model,
      'items': [
        for (final id in ids) {'id': id, 'text': punctuations[id]},
      ],
    };
    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  static Future<int> clearAll() async {
    final directory = Directory(path.join(appSupportDirPath, _folder));
    if (!directory.existsSync()) return 0;
    var count = 0;
    for (final entity in directory.listSync()) {
      if (entity is File) count++;
    }
    await directory.delete(recursive: true);
    return count;
  }

  static String _filePath(String key) =>
      path.join(appSupportDirPath, _folder, '${_safeKey(key)}.json');

  static String _safeKey(String key) =>
      key.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
}
