import 'package:PiliPlus/models_new/search/search_trending/list.dart';
import 'package:PiliPlus/utils/filter_audit.dart';

class SearchRcmdData {
  List<SearchTrendingItemModel>? list;

  SearchRcmdData({this.list});

  factory SearchRcmdData.fromJson(Map<String, dynamic> json) {
    List<SearchTrendingItemModel>? result;
    if (json['list'] case List raw) {
      result = <SearchTrendingItemModel>[];
      for (final rawItem in raw) {
        final item = SearchTrendingItemModel.fromJson(
          rawItem as Map<String, dynamic>,
        );
        if (FilterAudit.matchesBuiltIn(
          source: '搜索推荐',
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
    }
    return SearchRcmdData(list: result);
  }
}
