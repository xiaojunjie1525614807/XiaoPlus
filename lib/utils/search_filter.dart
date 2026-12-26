import 'package:PiliPlus/utils/storage_pref.dart';

/// Keyword filter for search results.
///
/// Like the other keyword filters, this uses a regular expression and can be
/// disabled by leaving it empty.
abstract final class SearchFilter {
  static RegExp? _regExp;

  static RegExp get regExp =>
      _regExp ??= RegExp(Pref.banWordForSearch, caseSensitive: false);

  static bool get enableFilter => regExp.pattern.isNotEmpty;

  static void update(RegExp value) => _regExp = value;

  static bool isBlockedAny(Iterable<String?> texts) {
    if (!enableFilter) return false;
    for (final text in texts) {
      if (text != null && text.isNotEmpty && regExp.hasMatch(text)) {
        return true;
      }
    }
    return false;
  }
}
