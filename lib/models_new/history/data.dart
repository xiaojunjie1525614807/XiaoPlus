import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/history/tab.dart';
import 'package:PiliPlus/utils/filter_audit.dart';
import 'package:PiliPlus/utils/filter_video_ref.dart';

class HistoryData {
  List<HistoryTab>? tab;
  List<HistoryItemModel>? list;

  HistoryData({this.tab, this.list});

  factory HistoryData.fromJson(Map<String, dynamic> json) {
    List<HistoryItemModel>? historyList;
    if (json['list'] case List raw) {
      historyList = <HistoryItemModel>[];
      for (final rawItem in raw) {
        final item = HistoryItemModel.fromJson(
          rawItem as Map<String, dynamic>,
        );
        if (FilterAudit.matchesBuiltIn(
          source: '历史记录',
          title: item.title ?? '',
          fields: [
            (field: '标题', text: item.title),
            (field: '显示标题', text: item.showTitle),
            (field: 'UP 主', text: item.authorName),
            (field: '标签', text: item.tagName),
          ],
          video: filteredVideoRefFromIds(
            bvid: item.history.bvid,
            aid: item.history.business == 'archive' ? item.history.oid : null,
            cid: item.history.cid,
            title: item.title,
            cover: item.cover,
          ),
        )) {
          continue;
        }
        historyList.add(item);
      }
    }
    return HistoryData(
      tab: (json['tab'] as List<dynamic>?)
          ?.map((e) => HistoryTab.fromJson(e as Map<String, dynamic>))
          .toList(),
      list: historyList,
    );
  }
}
