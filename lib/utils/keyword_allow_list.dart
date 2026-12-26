/// 首页推荐白名单：标题必须包含任意一个关键词。
///
/// 关键词使用 `|` 或换行分隔，按字面包含、不区分大小写匹配；留空表示不限制。
class KeywordAllowList {
  static final RegExp _separator = RegExp(r'[|｜\n]');

  final List<String> keywords;

  KeywordAllowList(
    String source, {
    Iterable<String> builtIn = const [],
  }) : keywords = List.unmodifiable({
         ...builtIn
             .map((e) => e.trim().toLowerCase())
             .where((e) => e.isNotEmpty),
         ...source
             .split(_separator)
             .map((e) => e.trim().toLowerCase())
             .where((e) => e.isNotEmpty),
       });

  bool get isEmpty => keywords.isEmpty;

  bool allows(String title) {
    if (keywords.isEmpty) {
      return true;
    }
    final lower = title.toLowerCase();
    return keywords.any(lower.contains);
  }
}
