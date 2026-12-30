/// 关键词过滤器的统一编译入口。
///
/// 内置词始终生效，用户配置的正则表达式会作为额外条件追加。
abstract final class FilterWords {
  static const String builtIn =
      '中国|辱|美国|港|塌|台湾|台海|臺灣|臺海|老|争议|右|扒|瓜|中美|中日|中韩|两岸|RH|rh|ru|华|底线|翻车|爱国|基本盘|盘盘|旭|军|鬼子|汉奸|汉j|汉jian|爆|歧视|言论';

  static final RegExp builtInRegExp = RegExp(builtIn, caseSensitive: false);
  static final RegExp _whitespace = RegExp(r'\s+');

  /// One built-in keyword hit and the field where it was found.
  static List<FilterWordHit> findBuiltInHits(
    Iterable<({String field, String? text})> fields,
  ) => findHits(builtInRegExp, fields);

  /// Finds every keyword hit for [regExp] in the supplied fields.
  static List<FilterWordHit> findHits(
    RegExp regExp,
    Iterable<({String field, String? text})> fields,
  ) {
    final hits = <FilterWordHit>[];
    final seen = <String>{};
    for (final field in fields) {
      final raw = field.text;
      if (raw == null || raw.isEmpty) continue;
      final text = raw.replaceAll(_whitespace, ' ').trim();
      if (text.isEmpty) continue;
      for (final match in regExp.allMatches(text)) {
        final word = match.group(0);
        if (word == null || word.isEmpty) continue;
        if (!seen.add('${field.field}\u0000$word')) continue;
        hits.add(
          FilterWordHit(
            field: field.field,
            word: word,
            snippet: _snippet(text, match.start, match.end),
          ),
        );
      }
    }
    return hits;
  }

  /// 内置强制词是否命中任意输入文本。
  static bool matchesBuiltIn(String? text) =>
      text != null && text.isNotEmpty && builtInRegExp.hasMatch(text);

  static bool matchesBuiltInAny(Iterable<String?> texts) {
    for (final text in texts) {
      if (matchesBuiltIn(text)) return true;
    }
    return false;
  }

  static String _snippet(String text, int start, int end) {
    const radius = 18;
    final from = start > radius ? start - radius : 0;
    final to = end + radius < text.length ? end + radius : text.length;
    return '${from > 0 ? '…' : ''}'
        '${text.substring(from, to)}'
        '${to < text.length ? '…' : ''}';
  }

  static RegExp compile(String source, {bool caseSensitive = false}) {
    final userPattern = source.trim();
    final pattern = userPattern.isEmpty
        ? builtIn
        : '(?:$userPattern)|(?:$builtIn)';
    try {
      return RegExp(pattern, caseSensitive: caseSensitive);
    } on FormatException {
      // 用户填写的正则损坏时，至少保证内置词仍然生效。
      return RegExp(builtIn, caseSensitive: caseSensitive);
    }
  }
}

class FilterWordHit {
  const FilterWordHit({
    required this.field,
    required this.word,
    required this.snippet,
  });

  /// Human-readable field name such as 标题 or 标签.
  final String field;

  /// The part that matched a built-in keyword.
  final String word;

  /// A short context excerpt containing [word].
  final String snippet;
}

/// A list item that was removed by a keyword filter.
class FilteredItemDetail {
  const FilteredItemDetail({
    required this.title,
    required this.hits,
    this.video,
  });

  final String title;
  final List<FilterWordHit> hits;

  /// The video that can be opened from this filtered list entry, if any.
  final FilteredVideoRef? video;
}

/// A video target attached to a filtered item.
class FilteredVideoRef {
  const FilteredVideoRef({
    this.bvid,
    this.aid,
    this.cid,
    this.title,
    this.cover,
  });

  final String? bvid;
  final int? aid;
  final int? cid;
  final String? title;
  final String? cover;
}
