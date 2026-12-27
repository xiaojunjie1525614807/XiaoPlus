import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_ai_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_cache_inspector.dart';
import 'package:PiliPlus/services/japanese/japanese_study_grouping_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_reading_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_segmentation_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timeline.dart';

/// Removes every local cache that can be linked to one video.
///
/// ASR caches are keyed by video, while DeepSeek caches are content-addressed.
/// New DeepSeek cache entries carry a `videoKey` tag. Older entries have no tag,
/// so their keys are rebuilt from the current ASR chain and deleted as well.
abstract final class JapaneseStudyCacheCleaner {
  static Future<int> clearVideo({
    required JapaneseStudyVideoRecord video,
    String? deepSeekModel,
  }) async {
    final videoKey = video.videoKey.trim();
    if (videoKey.isEmpty) return 0;
    final model = deepSeekModel?.trim() ?? '';

    final segmentationKeys = <String>{};
    final groupingKeys = <String>{};
    final analysisKeys = <String>{};

    if (model.isNotEmpty) {
      for (final record in video.models) {
        final raw = record.entry.cues;
        final split = JapaneseStudyTimeline.splitCues(raw);
        final candidates = <List<JapaneseSubtitleCue>>[raw, split];

        // Older entries may not have the segmentation/grouping steps. Try both
        // the pre-split and split chains and collect all their DeepSeek keys.
        for (final source in [raw, split]) {
          final segmentationKey = JapaneseStudySegmentationCache.cacheKey(
            cues: source,
            model: model,
          );
          segmentationKeys.add(segmentationKey);
          final segments =
              await JapaneseStudySegmentationCache.load(segmentationKey) ??
              const <int, List<String>>{};
          final expanded = JapaneseStudyTimeline.applySegments(
            source,
            segments,
          );
          candidates.add(expanded);

          final groupingKey = JapaneseStudyGroupingCache.cacheKey(
            cues: expanded,
            model: model,
          );
          groupingKeys.add(groupingKey);
          final groups = await JapaneseStudyGroupingCache.load(groupingKey);
          if (groups != null) {
            candidates.add(
              JapaneseStudyTimeline.applySentenceGroups(expanded, groups),
            );
          }
        }

        for (final cues in candidates) {
          // Clearing a video should drop both cached grammar variants.
          for (final grammar in const [true, false]) {
            analysisKeys.add(
              JapaneseStudyAiCache.cacheKey(
                cues: cues,
                model: model,
                grammar: grammar,
              ),
            );
          }
        }
      }
    }

    var count = 0;
    count += await JapaneseAsrCache.deleteForVideo(videoKey);
    count += await JapaneseStudySegmentationCache.deleteForVideo(videoKey);
    count += await JapaneseStudyGroupingCache.deleteForVideo(videoKey);
    count += await JapaneseStudyAiCache.deleteForVideo(videoKey);
    count += await JapaneseStudyReadingCache.deleteForVideo(videoKey);

    // Backfill deletion for caches written before video tags were added.
    for (final key in segmentationKeys) {
      if (await JapaneseStudySegmentationCache.deleteByKey(key)) count++;
    }
    for (final key in groupingKeys) {
      if (await JapaneseStudyGroupingCache.deleteByKey(key)) count++;
    }
    for (final key in analysisKeys) {
      if (await JapaneseStudyAiCache.deleteByKey(key)) count++;
    }
    return count;
  }
}
