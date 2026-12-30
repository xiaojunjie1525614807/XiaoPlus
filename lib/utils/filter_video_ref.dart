import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/filter_words.dart';

/// Builds a video target from a normal video model.
///
/// Live rooms, bangumi and other non-video cards cannot be reopened as a
/// regular UGC video, so they intentionally have no target here.
FilteredVideoRef? filteredVideoRefFromModel(BaseVideoItemModel video) {
  if (video is HorizontalVideoModel) {
    if (video.isLive == true || (video.redirectUrl?.isNotEmpty ?? false)) {
      return null;
    }
  }
  if (video is BaseRcmdVideoItemModel) {
    final goto = video.goto;
    if (goto != null && goto != 'av') return null;
  }
  return filteredVideoRefFromIds(
    bvid: video.bvid,
    aid: video.aid,
    cid: video.cid,
    title: video.title,
    cover: video.cover,
  );
}

/// Builds a video target from individual identifiers.
FilteredVideoRef? filteredVideoRefFromIds({
  String? bvid,
  int? aid,
  int? cid,
  String? title,
  String? cover,
}) {
  final id = bvid?.trim();
  final validBvid = id != null && id.toUpperCase().startsWith('BV');
  final validAid = aid != null && aid > 0 ? aid : null;
  if (!validBvid && validAid == null) return null;
  return FilteredVideoRef(
    bvid: validBvid ? id : null,
    aid: validAid,
    cid: cid != null && cid > 0 ? cid : null,
    title: title,
    cover: cover,
  );
}
