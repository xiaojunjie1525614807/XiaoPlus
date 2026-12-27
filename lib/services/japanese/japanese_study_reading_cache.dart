import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

/// Caches DeepSeek's context-based readings and kanji suggestions.
abstract final class JapaneseStudyReadingCache {
  static const String _folder = 'japanese_study/readings';
  static const int _schemaVersion = 1;

  static String cacheKey({
    required List<JapaneseReadingInput> lines,
    required String model,
  }) {
    final source = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              for (final line in lines)
                [
                  line.id,
                  line.text,
                  [
                    for (final token in line.tokens)
                      [
                        token.index,
                        token.text,
                        token.reading,
                        token.partOfSpeech,
                      ],
                  ],
                ],
            ]),
          ),
        )
        .toString();
    final payload =
        '$_schemaVersion\n'
        '${JapaneseDeepSeekConfig.readingPromptVersion}\n'
        '$model\n'
        '$source';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  static Future<Map<int, JapaneseReadingSuggestion>?> load(String key) async {
    try {
      final file = File(_filePath(key));
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      final rawItems = decoded['items'];
      if (rawItems is! List) return null;
      final result = <int, JapaneseReadingSuggestion>{};
      for (final rawItem in rawItems) {
        if (rawItem is! Map) continue;
        final rawId = rawItem['id'];
        final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
        if (id == null) continue;
        final rawTokens = rawItem['tokens'];
        if (rawTokens is! List) continue;
        final readings = <int, String>{};
        final kanji = <int, String>{};
        for (final rawToken in rawTokens) {
          if (rawToken is! Map) continue;
          final rawIndex = rawToken['i'];
          final index = rawIndex is int
              ? rawIndex
              : int.tryParse(rawIndex?.toString() ?? '');
          if (index == null) continue;
          final reading = rawToken['reading']?.toString().trim() ?? '';
          if (reading.isNotEmpty) readings[index] = reading;
          final suggested = rawToken['kanji']?.toString().trim() ?? '';
          if (suggested.isNotEmpty) kanji[index] = suggested;
        }
        if (readings.isNotEmpty || kanji.isNotEmpty) {
          result[id] = JapaneseReadingSuggestion(
            readings: readings,
            kanji: kanji,
          );
        }
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save({
    required String key,
    required String model,
    required Map<int, JapaneseReadingSuggestion> suggestions,
    String? videoKey,
  }) async {
    final file = File(_filePath(key));
    await file.parent.create(recursive: true);
    final ids = suggestions.keys.toList()..sort();
    final payload = <String, Object?>{
      'version': _schemaVersion,
      'promptVersion': JapaneseDeepSeekConfig.readingPromptVersion,
      'model': model,
      if (videoKey != null && videoKey.trim().isNotEmpty)
        'videoKey': videoKey.trim(),
      'items': [
        for (final id in ids)
          <String, Object?>{
            'id': id,
            'tokens': [
              for (final index in {
                ...suggestions[id]!.readings.keys,
                ...suggestions[id]!.kanji.keys,
              }.toList()..sort())
                <String, Object?>{
                  'i': index,
                  if (suggestions[id]!.readings[index] case final reading?
                      when reading.isNotEmpty)
                    'reading': reading,
                  if (suggestions[id]!.kanji[index] case final suggested?
                      when suggested.isNotEmpty)
                    'kanji': suggested,
                },
            ],
          },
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
