import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/utils/filter_audit.dart';
import 'package:PiliPlus/utils/filter_video_ref.dart';

class FavDetailData {
  FavFolderInfo? info;
  List<FavDetailItemModel>? medias;
  bool? hasMore;

  FavDetailData({this.info, this.medias, this.hasMore});

  factory FavDetailData.fromJson(
    Map<String, dynamic> json, {
    bool pageDesc = false,
  }) {
    final rawMedias = pageDesc
        ? (json['medias'] as List<dynamic>?)?.reversed
        : (json['medias'] as List<dynamic>?);
    List<FavDetailItemModel>? medias;
    if (rawMedias != null) {
      medias = <FavDetailItemModel>[];
      for (final raw in rawMedias) {
        final item = FavDetailItemModel.fromJson(
          raw as Map<String, dynamic>,
        );
        if (FilterAudit.matchesBuiltIn(
          source: '收藏',
          title: item.title ?? '',
          fields: [
            (field: '标题', text: item.title),
            (field: '简介', text: item.intro),
            (field: 'UP 主', text: item.upper?.name),
          ],
          video: filteredVideoRefFromIds(
            bvid: item.bvid,
            cid: item.ugc?.firstCid,
            title: item.title,
            cover: item.cover,
          ),
        )) {
          continue;
        }
        medias.add(item);
      }
    }
    return FavDetailData(
      info: json['info'] == null
          ? null
          : FavFolderInfo.fromJson(json['info'] as Map<String, dynamic>),
      medias: medias,
      hasMore: json['has_more'] as bool?,
    );
  }
}
