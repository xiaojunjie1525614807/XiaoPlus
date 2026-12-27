import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

/// Caches DeepSeek sentence boundaries for long, unpunctuated ASR cues.
abstract final class JapaneseStudySegmentationCache {
  static const String _folder = 'japanese_study/segments';
  static const String _legacyFolder = 'japanese_study/punctuation';
  static const int _schemaVersion = 1;

  static String cacheKey({
    required List<JapaneseSubtitleCue> cues,
    required String model,
  }) {
    final source = sha256
        .convert(utf8.encode(jsonEncode(cues.map((cue) => cue.text).toList())))
        .toString();
    final payload =
        '$_schemaVersion\n'
        '${JapaneseDeepSeekConfig.segmentationPromptVersion}\n'
        '$model\n'
        '$source';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  static Future<Map<int, List<String>>?> load(String key) async {
    try {
      final file = File(_filePath(key));
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      final rawItems = decoded['items'];
      if (rawItems is! List) return null;
      final result = <int, List<String>>{};
      for (final item in rawItems) {
        if (item is! Map) continue;
        final rawId = item['id'];
        final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
        final rawSegments = item['segments'];
        if (id == null || rawSegments is! List) continue;
        final segments = [
          for (final segment in rawSegments)
            if (segment is String && segment.trim().isNotEmpty) segment.trim(),
        ];
        if (segments.isNotEmpty) result[id] = segments;
      }
      return result.isEmpty ? null : result;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save({
    required String key,
    required String model,
    required Map<int, List<String>> segments,
    String? videoKey,
  }) async {
    final file = File(_filePath(key));
    await file.parent.create(recursive: true);
    final ids = segments.keys.toList()..sort();
    final payload = <String, Object?>{
      'version': _schemaVersion,
      'promptVersion': JapaneseDeepSeekConfig.segmentationPromptVersion,
      'model': model,
      if (videoKey != null && videoKey.trim().isNotEmpty)
        'videoKey': videoKey.trim(),
      'items': [
        for (final id in ids) {'id': id, 'segments': segments[id]},
      ],
    };
    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  static Future<bool> deleteByKey(String key) async {
    final file = File(_filePath(key));
    if (!file.existsSync()) return false;
    await file.delete();
    return true;
  }

  static Future<int> deleteForVideo(String videoKey) async {
    final normalized = videoKey.trim();
    if (normalized.isEmpty) return 0;
    var count = 0;
    for (final folder in const [_folder, _legacyFolder]) {
      final directory = Directory(path.join(appSupportDirPath, folder));
      if (!directory.existsSync()) continue;
      for (final entity in directory.listSync()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        try {
          final decoded = jsonDecode(entity.readAsStringSync());
          if (decoded is! Map || decoded['videoKey'] != normalized) continue;
          await entity.delete();
          count++;
        } catch (_) {
          // Ignore a damaged or locked cache file and keep clearing the rest.
        }
      }
    }
    return count;
  }

  static Future<int> clearAll() async {
    var count = 0;
    for (final folder in const [_folder, _legacyFolder]) {
      final directory = Directory(path.join(appSupportDirPath, folder));
      if (!directory.existsSync()) continue;
      for (final entity in directory.listSync()) {
        if (entity is File) count++;
      }
      await directory.delete(recursive: true);
    }
    return count;
  }

  static String _filePath(String key) =>
      path.join(appSupportDirPath, _folder, '${_safeKey(key)}.json');

  static String _safeKey(String key) =>
      key.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
}
