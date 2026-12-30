import 'package:PiliPlus/utils/filter_audit.dart';

class SearchSuggestModel {
  SearchSuggestModel({
    this.tag,
  });

  List<SearchSuggestItem>? tag;

  SearchSuggestModel.fromJson(Map<String, dynamic> json) {
    if (json['tag'] case List raw) {
      final result = <SearchSuggestItem>[];
      for (final rawItem in raw) {
        final item = SearchSuggestItem.fromJson(rawItem);
        if (FilterAudit.matchesBuiltIn(
          source: '搜索建议',
          title: item.term ?? item.textRich,
          fields: [
            (field: '搜索词', text: item.term),
            (field: '显示名', text: item.textRich),
          ],
        )) {
          continue;
        }
        result.add(item);
      }
      tag = result;
    }
  }
}

class SearchSuggestItem {
  String? term;
  late String textRich;

  SearchSuggestItem.fromJson(Map<String, dynamic> json) {
    term = json['term'];
    textRich = json['name'];
  }
}
