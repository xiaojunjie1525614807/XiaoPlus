import 'package:PiliPlus/models_new/search/search_rcmd/data.dart';
import 'package:PiliPlus/models_new/search/search_trending/list.dart';
import 'package:PiliPlus/utils/filter_audit.dart';

class SearchTrendingData extends SearchRcmdData {
  late int topCount;

  SearchTrendingData.fromJson(
    Map<String, dynamic> json, {
    bool needsTop = false,
  }) {
    if (json['list'] case List raw) {
      final result = <SearchTrendingItemModel>[];
      for (final rawItem in raw) {
        final item = SearchTrendingItemModel.fromJson(rawItem);
        if (FilterAudit.matchesBuiltIn(
          source: '热搜',
          title: item.keyword,
          fields: [
            (field: '关键词', text: item.keyword),
            (field: '显示名', text: item.showName),
            (field: '推荐理由', text: item.recommendReason),
          ],
        )) {
          continue;
        }
        result.add(item);
      }
      list = result;
    }
    if (needsTop) {
      List<SearchTrendingItemModel>? topList;
      if (json['top_list'] case List raw) {
        topList = <SearchTrendingItemModel>[];
        for (final rawItem in raw) {
          final item = SearchTrendingItemModel.fromJson(rawItem);
          if (FilterAudit.matchesBuiltIn(
            source: '热搜',
            title: item.keyword,
            fields: [
              (field: '关键词', text: item.keyword),
              (field: '显示名', text: item.showName),
              (field: '推荐理由', text: item.recommendReason),
            ],
          )) {
            continue;
          }
          topList.add(item);
        }
      }
      topCount = topList?.length ?? 0;
      if (topList != null && topList.isNotEmpty) {
        if (list != null) {
          list!.insertAll(0, topList);
        } else {
          list = topList;
        }
      }
    }
  }
}
