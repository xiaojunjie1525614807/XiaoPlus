import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

/// Caches DeepSeek's grouping of consecutive study fragments into complete
/// grammatical sentences.
abstract final class JapaneseStudyGroupingCache {
  static const String _folder = 'japanese_study/sentence_groups';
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
        '${JapaneseDeepSeekConfig.groupingPromptVersion}\n'
        '$model\n'
        '$source';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  static Future<List<List<int>>?> load(String key) async {
    try {
      final file = File(_filePath(key));
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      final itemCount = decoded['itemCount'];
      final rawGroups = decoded['groups'];
      if (itemCount is! int || rawGroups is! List) return null;
      final groups = <List<int>>[];
      var expected = 0;
      for (final rawGroup in rawGroups) {
        if (rawGroup is! List) return null;
        final group = <int>[];
        for (final rawIndex in rawGroup) {
          if (rawIndex is! int || rawIndex != expected++) return null;
          group.add(rawIndex);
        }
        if (group.isEmpty) return null;
        groups.add(group);
      }
      if (expected != itemCount) return null;
      return groups;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save({
    required String key,
    required String model,
    required int itemCount,
    required List<List<int>> groups,
    String? videoKey,
  }) async {
    final file = File(_filePath(key));
    await file.parent.create(recursive: true);
    final payload = <String, Object?>{
      'version': _schemaVersion,
      'promptVersion': JapaneseDeepSeekConfig.groupingPromptVersion,
      'model': model,
      if (videoKey != null && videoKey.trim().isNotEmpty)
        'videoKey': videoKey.trim(),
      'itemCount': itemCount,
      'groups': groups,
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
    final directory = Directory(path.join(appSupportDirPath, _folder));
    if (!directory.existsSync()) return 0;
    var count = 0;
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
    return count;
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
