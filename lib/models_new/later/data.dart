import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/utils/filter_audit.dart';
import 'package:PiliPlus/utils/filter_video_ref.dart';

class LaterData {
  int? count;
  List<LaterItemModel>? list;

  LaterData({this.count, this.list});

  factory LaterData.fromJson(Map<String, dynamic> json) {
    List<LaterItemModel>? laterList;
    if (json['list'] case List raw) {
      laterList = <LaterItemModel>[];
      for (final rawItem in raw) {
        final item = LaterItemModel.fromJson(
          rawItem as Map<String, dynamic>,
        );
        if (FilterAudit.matchesBuiltIn(
          source: '稍后再看',
          title: item.title ?? '',
          fields: [
            (field: '标题', text: item.title),
            (field: '副标题', text: item.subtitle),
            (field: 'UP 主', text: item.owner?.name),
          ],
          video: item.isPgc == true
              ? null
              : filteredVideoRefFromIds(
                  bvid: item.bvid,
                  aid: item.aid,
                  cid: item.cid,
                  title: item.title,
                  cover: item.pic,
                ),
        )) {
          continue;
        }
        laterList.add(item);
      }
    }
    return LaterData(
      count: json['count'] as int?,
      list: laterList,
    );
  }
}
