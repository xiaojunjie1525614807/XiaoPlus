import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

/// Caches DeepSeek translations/grammar notes for a set of Japanese cues.
///
/// The key includes the prompt version, model, grammar toggle and a hash of the
/// source texts, so changing any of them never reuses stale analysis.
abstract final class JapaneseStudyAiCache {
  static const String _folder = 'japanese_study/ai';
  static const int _schemaVersion = 1;

  static String cacheKey({
    required List<JapaneseSubtitleCue> cues,
    required String model,
    required bool grammar,
  }) {
    final source = sha256
        .convert(utf8.encode(cues.map((cue) => cue.text).join('\n')))
        .toString();
    final payload =
        '$_schemaVersion\n'
        '${JapaneseDeepSeekConfig.promptVersion}\n'
        '$model\n'
        '$grammar\n'
        '$source';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  static Future<JapaneseDeepSeekAnalysis?> load(String key) async {
    try {
      final file = File(_filePath(key));
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      final rawItems = decoded['items'];
      if (rawItems is! List) return null;
      final translations = <int, String>{};
      final grammarNotes = <int, String>{};
      for (final item in rawItems) {
        if (item is! Map) continue;
        final rawId = item['id'];
        final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
        if (id == null) continue;
        final translation = item['translation']?.toString().trim() ?? '';
        if (translation.isNotEmpty) {
          translations[id] = translation;
        }
        final grammar = item['grammar']?.toString().trim() ?? '';
        if (grammar.isNotEmpty) grammarNotes[id] = grammar;
      }
      if (translations.isEmpty) return null;
      return JapaneseDeepSeekAnalysis(
        translations: translations,
        grammarNotes: grammarNotes,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<bool> contains(String key) async {
    try {
      return File(_filePath(key)).existsSync();
    } catch (_) {
      return false;
    }
  }

  static Future<void> save({
    required String key,
    required String model,
    required bool grammar,
    required JapaneseDeepSeekAnalysis analysis,
    String? videoKey,
  }) async {
    final file = File(_filePath(key));
    await file.parent.create(recursive: true);
    final ids = {
      ...analysis.translations.keys,
      ...analysis.grammarNotes.keys,
    }.toList()..sort();
    final items = [
      for (final id in ids)
        <String, Object>{
          'id': id,
          'translation': analysis.translations[id] ?? '',
          if (analysis.grammarNotes[id] != null)
            'grammar': analysis.grammarNotes[id]!,
        },
    ];
    final payload = <String, Object?>{
      'version': _schemaVersion,
      'promptVersion': JapaneseDeepSeekConfig.promptVersion,
      'model': model,
      'grammar': grammar,
      if (videoKey != null && videoKey.trim().isNotEmpty)
        'videoKey': videoKey.trim(),
      'items': items,
    };
    await file.writeAsString(jsonEncode(payload), flush: true);
  }

  static Future<bool> deleteByKey(String key) async {
    final file = File(_filePath(key));
    if (!file.existsSync()) return false;
    await file.delete();
    return true;
  }

  /// Deletes analyses tagged with one video. Caches saved before video tags
  /// were added are removed by the cache cleaner using their derived keys.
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
