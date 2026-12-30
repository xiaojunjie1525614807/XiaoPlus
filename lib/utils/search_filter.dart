import 'package:PiliPlus/utils/filter_words.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

/// Keyword filter for search results.
///
/// 关键词过滤使用正则，并始终附加内置强制词。
abstract final class SearchFilter {
  static RegExp? _regExp;

  static RegExp get regExp =>
      _regExp ??= FilterWords.compile(Pref.banWordForSearch);

  static bool get enableFilter => regExp.pattern.isNotEmpty;

  static void update(RegExp value) => _regExp = value;

  static List<FilterWordHit> keywordHits(
    Iterable<({String field, String? text})> fields,
  ) => FilterWords.findHits(regExp, fields);

  static bool isBlockedAny(Iterable<String?> texts) {
    if (!enableFilter) return false;
    for (final text in texts) {
      if (text != null && text.isNotEmpty && regExp.hasMatch(text)) {
        return true;
      }
    }
    return false;
  }

  /// Whether any of [texts] literally contains the search query.
  ///
  /// This is a plain (case-insensitive) substring check, not a regex.
  static bool matchesQuery(String? keyword, Iterable<String?> texts) {
    final query = keyword?.trim();
    if (query == null || query.isEmpty) return true;
    final lowerQuery = query.toLowerCase();
    for (final text in texts) {
      if (text != null && text.toLowerCase().contains(lowerQuery)) {
        return true;
      }
    }
    return false;
  }

  /// Applies the "search results must contain the search term" setting.
  static bool allowByQuery(String? keyword, Iterable<String?> texts) =>
      !Pref.requireSearchKeyword || matchesQuery(keyword, texts);
}
