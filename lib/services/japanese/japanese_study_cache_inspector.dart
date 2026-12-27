import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
import 'package:PiliPlus/services/japanese/japanese_study_ai_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_grouping_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_segmentation_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timeline.dart';

/// DeepSeek status for one ASR cache entry.
class JapaneseStudyAsrRecord {
  const JapaneseStudyAsrRecord({
    required this.entry,
    required this.modelLabel,
    required this.analyzed,
  });

  final JapaneseAsrCacheEntry entry;
  final String modelLabel;
  final bool analyzed;
}

/// All locally cached ASR models for one video.
class JapaneseStudyVideoRecord {
  const JapaneseStudyVideoRecord({
    required this.videoKey,
    required this.models,
    this.title,
    this.bvid,
    this.cover,
    this.cid,
    this.aid,
    this.videoType,
    this.epId,
    this.seasonId,
    this.pgcType,
  });

  final String videoKey;
  final String? title;
  final String? bvid;
  final String? cover;
  final int? cid;
  final int? aid;
  final String? videoType;
  final int? epId;
  final int? seasonId;
  final int? pgcType;
  final List<JapaneseStudyAsrRecord> models;

  bool get analyzed => models.any((model) => model.analyzed);

  DateTime get updatedAt => models
      .map((model) => model.entry.createdAt)
      .reduce((a, b) => a.isAfter(b) ? a : b);

  String get preview {
    if (models.isEmpty || models.first.entry.cues.isEmpty) return videoKey;
    final text = models.first.entry.cues.first.text.replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    return text.length <= 28 ? text : '${text.substring(0, 28)}…';
  }
}

class JapaneseStudyCacheInspection {
  const JapaneseStudyCacheInspection({
    required this.videos,
    required this.deepSeekReady,
    required this.deepSeekModel,
    required this.grammarEnabled,
  });

  final List<JapaneseStudyVideoRecord> videos;
  final bool deepSeekReady;
  final String deepSeekModel;
  final bool grammarEnabled;
}

/// Rebuilds the same cache keys as the study page, without calling DeepSeek.
///
/// The resulting list shows which videos already have a local ASR cache and
/// whether the current DeepSeek settings have an analysis cache for each ASR
/// variant.
abstract final class JapaneseStudyCacheInspector {
  static Future<JapaneseStudyCacheInspection> inspect() async {
    final config = await JapaneseDeepSeekSettings.load();
    final entries = await JapaneseAsrCache.scan();
    final ready = config.canAutoTranslate;

    final grouped = <String, List<JapaneseStudyAsrRecord>>{};
    for (final entry in entries) {
      var analyzed = false;
      if (ready) {
        try {
          final split = JapaneseStudyTimeline.splitCues(entry.cues);
          final segments =
              await JapaneseStudySegmentationCache.load(
                JapaneseStudySegmentationCache.cacheKey(
                  cues: split,
                  model: config.model,
                ),
              ) ??
              const <int, List<String>>{};
          final expanded = JapaneseStudyTimeline.applySegments(split, segments);
          var finalCues = expanded;
          var groupingKnown = true;
          if (expanded.length > 1) {
            final groups = await JapaneseStudyGroupingCache.load(
              JapaneseStudyGroupingCache.cacheKey(
                cues: expanded,
                model: config.model,
              ),
            );
            if (groups == null) {
              groupingKnown = false;
            } else {
              finalCues = JapaneseStudyTimeline.applySentenceGroups(
                expanded,
                groups,
              );
            }
          }
          if (groupingKnown) {
            final aiKey = JapaneseStudyAiCache.cacheKey(
              cues: finalCues,
              model: config.model,
              grammar: config.grammarEnabled,
            );
            analyzed = await JapaneseStudyAiCache.contains(aiKey);
          }
        } catch (_) {
          analyzed = false;
        }
      }
      grouped
          .putIfAbsent(entry.baseKey, () => [])
          .add(
            JapaneseStudyAsrRecord(
              entry: entry,
              modelLabel: _modelLabel(entry.model),
              analyzed: analyzed,
            ),
          );
    }

    final videos = <JapaneseStudyVideoRecord>[];
    for (final pair in grouped.entries) {
      final models = pair.value
        ..sort((a, b) => b.entry.createdAt.compareTo(a.entry.createdAt));
      final first = models.first.entry;
      final title = models
          .map((model) => model.entry.title)
          .firstWhere(
            (value) => value != null && value.isNotEmpty,
            orElse: () => null,
          );
      final cover = models
          .map((model) => model.entry.cover)
          .firstWhere(
            (value) => value != null && value.isNotEmpty,
            orElse: () => null,
          );
      final bvid = models
          .map((model) => model.entry.bvid)
          .firstWhere(
            (value) => value != null && value.isNotEmpty,
            orElse: () => null,
          );
      videos.add(
        JapaneseStudyVideoRecord(
          videoKey: pair.key,
          title: title,
          bvid: bvid,
          cover: cover,
          cid: first.cid,
          aid: first.aid,
          videoType: first.videoType,
          epId: first.epId,
          seasonId: first.seasonId,
          pgcType: first.pgcType,
          models: models,
        ),
      );
    }
    videos.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return JapaneseStudyCacheInspection(
      videos: videos,
      deepSeekReady: ready,
      deepSeekModel: config.model,
      grammarEnabled: config.grammarEnabled,
    );
  }

  static String _modelLabel(String id) {
    for (final model in JapaneseLocalAsrModel.values) {
      if (model.id == id) return model.shortName;
    }
    return id.isEmpty ? 'AI 识别' : id;
  }
}
