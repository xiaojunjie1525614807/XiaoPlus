import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

/// One cached AI-recognition result, including the video metadata available
/// when it was saved.
class JapaneseAsrCacheEntry {
  const JapaneseAsrCacheEntry({
    required this.key,
    required this.baseKey,
    required this.variant,
    required this.model,
    required this.createdAt,
    required this.cues,
    this.title,
    this.bvid,
    this.cid,
    this.aid,
    this.cover,
    this.videoType,
    this.epId,
    this.seasonId,
    this.pgcType,
  });

  final String key;
  final String baseKey;
  final String variant;
  final String model;
  final DateTime createdAt;
  final List<JapaneseSubtitleCue> cues;
  final String? title;
  final String? bvid;
  final int? cid;
  final int? aid;
  final String? cover;
  final String? videoType;
  final int? epId;
  final int? seasonId;
  final int? pgcType;
}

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

  /// Lists all cached ASR entries, newest first.
  ///
  /// Files created before video metadata was stored still work: the bvid / cid
  /// is recovered from the cache key and the title is filled in by the UI when
  /// possible.
  static Future<List<JapaneseAsrCacheEntry>> scan() async {
    final directory = Directory(_directoryPath());
    if (!directory.existsSync()) return const [];
    final entries = <JapaneseAsrCacheEntry>[];
    for (final entity in directory.listSync()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final decoded = jsonDecode(entity.readAsStringSync());
        if (decoded is! Map) continue;
        final cues = _parseCues(decoded['cues']);
        if (cues.isEmpty) continue;
        final key = path.basenameWithoutExtension(entity.path);
        final (baseKey, variant) = _splitKey(key);
        final (parsedBvid, parsedAid, parsedCid) = _parseVideoKey(baseKey);
        final storedBvid = decoded['bvid']?.toString().trim() ?? '';
        final storedTitle = decoded['title']?.toString().trim() ?? '';
        final storedCover = decoded['cover']?.toString().trim() ?? '';
        entries.add(
          JapaneseAsrCacheEntry(
            key: key,
            baseKey: baseKey,
            variant: variant,
            model: decoded['model']?.toString() ?? '',
            createdAt:
                DateTime.tryParse(decoded['createdAt']?.toString() ?? '') ??
                entity.lastModifiedSync().toUtc(),
            cues: cues,
            title: storedTitle.isEmpty ? null : storedTitle,
            bvid: storedBvid.isNotEmpty ? storedBvid : parsedBvid,
            cid: _toInt(decoded['cid']) ?? parsedCid,
            aid: _toInt(decoded['aid']) ?? parsedAid,
            cover: storedCover.isEmpty ? null : storedCover,
            videoType: _nonEmpty(decoded['videoType']),
            epId: _toInt(decoded['epId']),
            seasonId: _toInt(decoded['seasonId']),
            pgcType: _toInt(decoded['pgcType']),
          ),
        );
      } catch (_) {
        // Ignore a damaged cache file and keep listing the rest.
      }
    }
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return entries;
  }

  static Future<List<JapaneseSubtitleCue>?> load(String key) async {
    try {
      final file = File(_filePath(key));
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      final rawCues = decoded is Map ? decoded['cues'] : decoded;
      final cues = _parseCues(rawCues);
      if (cues.isEmpty) return null;
      return cues;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save({
    required String key,
    required List<JapaneseSubtitleCue> cues,
    required String model,
    String? title,
    String? bvid,
    int? cid,
    int? aid,
    String? cover,
    String? videoType,
    int? epId,
    int? seasonId,
    int? pgcType,
  }) async {
    final file = File(_filePath(key));
    await file.parent.create(recursive: true);
    final payload = <String, Object?>{
      'version': 1,
      'model': model,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (bvid != null && bvid.trim().isNotEmpty) 'bvid': bvid.trim(),
      if (cid != null && cid > 0) 'cid': cid,
      if (aid != null && aid > 0) 'aid': aid,
      if (cover != null && cover.trim().isNotEmpty) 'cover': cover.trim(),
      if (videoType != null && videoType.trim().isNotEmpty)
        'videoType': videoType.trim(),
      'epId': ?epId,
      'seasonId': ?seasonId,
      'pgcType': ?pgcType,
      'cues': [
        for (final cue in cues)
          <String, Object?>{
            'start': cue.start.inMilliseconds,
            'end': cue.end.inMilliseconds,
            'text': cue.text,
            if (cue.timing case final timing? when timing.isNotEmpty)
              'timing': [
                for (final mark in timing)
                  <String, Object?>{
                    'offset': mark.offset,
                    'time': mark.time.inMilliseconds,
                  },
              ],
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

  /// Deletes every ASR model variant cached for one video (bvid/cid or aid/cid).
  static Future<int> deleteForVideo(String baseKey) async {
    final directory = Directory(_directoryPath());
    if (!directory.existsSync()) return 0;
    var count = 0;
    for (final entity in directory.listSync()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final key = path.basenameWithoutExtension(entity.path);
        final (entryBaseKey, _) = _splitKey(key);
        if (entryBaseKey != baseKey) continue;
        await entity.delete();
        count++;
      } catch (_) {
        // Ignore a damaged or locked cache file and keep clearing the rest.
      }
    }
    return count;
  }

  static List<JapaneseSubtitleCue> _parseCues(Object? rawCues) {
    if (rawCues is! List) return const [];
    final cues = <JapaneseSubtitleCue>[];
    for (final item in rawCues) {
      if (item is! Map) continue;
      final start = _toDuration(item['start']);
      final end = _toDuration(item['end']);
      final text = item['text']?.toString().trim() ?? '';
      if (text.isEmpty || end <= start) continue;
      cues.add(
        JapaneseSubtitleCue(
          start: start,
          end: end,
          text: text,
          timing: _parseTiming(item['timing'], text.length),
        ),
      );
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  static List<JapaneseTimingMark>? _parseTiming(Object? raw, int textLength) {
    if (raw is! List) return null;
    final marks = <JapaneseTimingMark>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final offset = _toInt(item['offset']);
      final time = _toInt(item['time']);
      if (offset == null ||
          time == null ||
          offset < 0 ||
          offset >= textLength ||
          time < 0) {
        continue;
      }
      marks.add(
        JapaneseTimingMark(
          offset: offset,
          time: Duration(milliseconds: time),
        ),
      );
    }
    if (marks.isEmpty) return null;
    marks.sort((a, b) => a.offset.compareTo(b.offset));
    return marks;
  }

  static (String, String) _splitKey(String key) {
    final first = key.indexOf('_');
    if (first < 0) return (key, '');
    final second = key.indexOf('_', first + 1);
    if (second < 0) return (key, '');
    return (key.substring(0, second), key.substring(second + 1));
  }

  static (String?, int?, int?) _parseVideoKey(String baseKey) {
    final separator = baseKey.indexOf('_');
    if (separator < 0) return (null, null, null);
    final videoId = baseKey.substring(0, separator);
    final cid = int.tryParse(baseKey.substring(separator + 1));
    if (videoId.startsWith('av')) {
      return (null, int.tryParse(videoId.substring(2)), cid);
    }
    return (videoId, null, cid);
  }

  static int? _toInt(Object? value) => switch (value) {
    int value => value,
    num value => value.toInt(),
    String value => int.tryParse(value),
    _ => null,
  };

  static String? _nonEmpty(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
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
