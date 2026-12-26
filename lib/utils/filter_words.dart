/// 关键词过滤器的统一编译入口。
///
/// 内置词始终生效，用户配置的正则表达式会作为额外条件追加。
abstract final class FilterWords {
  static const String builtIn = '中|辱|美|港|塌|台|臺|老';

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
