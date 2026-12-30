import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/filter_video_ref.dart';
import 'package:PiliPlus/utils/filter_words.dart';
import 'package:PiliPlus/utils/keyword_allow_list.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

abstract final class RecommendFilter {
  static const List<String> builtInAllowWords = ['AI', '日腐'];

  static int minDurationForRcmd = Pref.minDurationForRcmd;
  static int minPlayForRcmd = Pref.minPlayForRcmd;
  static int minLikeRatioForRecommend = Pref.minLikeRatioForRecommend;
  static bool exemptFilterForFollowed = Pref.exemptFilterForFollowed;
  static bool applyFilterToRelatedVideos = Pref.applyFilterToRelatedVideos;
  static bool enableRelatedTagFilter = Pref.enableRelatedTagFilter;
  static RegExp rcmdRegExp = FilterWords.compile(Pref.banWordForRecommend);
  static bool enableFilter = rcmdRegExp.pattern.isNotEmpty;
  static KeywordAllowList allowList = KeywordAllowList(
    Pref.allowWordForRecommend,
    builtIn: builtInAllowWords,
  );

  static void setAllowWords(String source) {
    allowList = KeywordAllowList(source, builtIn: builtInAllowWords);
  }

  static List<FilterWordHit> keywordHits(BaseSimpleVideoItemModel videoItem) {
    if (!enableFilter) return const [];
    return FilterWords.findHits(rcmdRegExp, [
      (field: '标题', text: videoItem.title),
      (field: 'UP 主', text: videoItem.owner.name),
      for (final tag in videoItem.tagNames ?? const <String>[])
        (field: '标签', text: tag),
    ]);
  }

  // (web/app)rcmd
  static bool filterWithExempt(
    BaseVideoItemModel videoItem, {
    void Function(FilteredItemDetail)? onKeywordFiltered,
  }) {
    // 过滤词优先于白名单和已关注UP豁免；白名单始终包含内置词 AI|日腐。
    if (filterKeyword(videoItem)) {
      final hits = keywordHits(videoItem);
      if (hits.isNotEmpty) {
        onKeywordFiltered?.call(
          FilteredItemDetail(
            title: videoItem.title,
            hits: hits,
            video: filteredVideoRefFromModel(videoItem),
          ),
        );
      }
      return true;
    }
    if (!allowList.allows(videoItem.title)) {
      return true;
    }
    //由于相关视频中没有已关注标签，只能视为非关注视频
    if (videoItem.isFollowed && exemptFilterForFollowed) {
      return false;
    }
    return filterMetrics(videoItem);
  }

  /// hot/rank/[filterAll]
  static bool filterLikeRatio(int? like, int? view) {
    if (view != null) {
      return (view > -1 && view < minPlayForRcmd) ||
          (like != null &&
              like > -1 &&
              like * 100 < minLikeRatioForRecommend * view);
    }
    return false;
  }

  /// hot/rank/[filterAll]
  static bool filterText(String? text) {
    return text != null && enableFilter && rcmdRegExp.hasMatch(text);
  }

  /// hot/rank/[filterAll]
  static bool filterTitle(String title) {
    return filterText(title);
  }

  /// 标题、UP 主和标签，任一命中关键词即过滤。
  static bool filterKeyword(BaseSimpleVideoItemModel videoItem) {
    if (!enableFilter) return false;
    return filterText(videoItem.title) ||
        filterText(videoItem.owner.name) ||
        (videoItem.tagNames?.any(rcmdRegExp.hasMatch) ?? false);
  }

  /// [filterAll]
  static bool filterDuration(int duration) {
    return duration > 0 && duration < minDurationForRcmd;
  }

  /// 时长、播放量和点赞率过滤器（可用开关关闭，不包含强制关键词）。
  static bool filterMetrics(BaseVideoItemModel videoItem) {
    return filterDuration(videoItem.duration) ||
        filterLikeRatio(videoItem.stat.like, videoItem.stat.view);
  }

  /// related/[filterWithExempt]
  static bool filterAll(BaseVideoItemModel videoItem) {
    return filterMetrics(videoItem) || filterKeyword(videoItem);
  }
}
