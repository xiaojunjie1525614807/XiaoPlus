/// 关键词过滤器的统一编译入口。
///
/// 内置词始终生效，用户配置的正则表达式会作为额外条件追加。
abstract final class FilterWords {
  static const String builtIn =
      '中国|辱|美国|港|塌|台|臺|老|争议|右|扒|瓜|中美|中日|中韩|两岸|RH|rh|ru|华|底线|翻车|爱国|盘|旭|军|鬼子|汉奸|汉j|汉jian|爆|歧视|言论';

  static final RegExp builtInRegExp = RegExp(builtIn, caseSensitive: false);

  /// 内置强制词是否命中任意输入文本。
  static bool matchesBuiltIn(String? text) =>
      text != null && text.isNotEmpty && builtInRegExp.hasMatch(text);

  static bool matchesBuiltInAny(Iterable<String?> texts) {
    for (final text in texts) {
      if (matchesBuiltIn(text)) return true;
    }
    return false;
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
