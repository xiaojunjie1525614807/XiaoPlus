import 'package:PiliPlus/utils/filter_words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FilterWords', () {
    test('always applies the built-in forced words', () {
      final regex = FilterWords.compile('');

      expect(regex.hasMatch('普通标题'), isFalse);
      for (final word in ['中', '辱', '美', '港', '塌', '台', '臺', '老']) {
        expect(
          regex.hasMatch('前缀 $word 后缀'),
          isTrue,
          reason: '内置词 $word 应该生效',
        );
      }
    });

    test('combines user patterns with the built-in words', () {
      final regex = FilterWords.compile('广告|推广');

      expect(regex.hasMatch('这是一条广告'), isTrue);
      expect(regex.hasMatch('普通标题'), isFalse);
      expect(regex.hasMatch('里面有台字'), isTrue);
    });

    test('keeps the built-in words active when a user regex is invalid', () {
      final regex = FilterWords.compile('(');

      expect(regex.hasMatch('普通标题'), isFalse);
      expect(regex.hasMatch('里面有台字'), isTrue);
    });

    test('remains case-insensitive by default', () {
      final regex = FilterWords.compile('spam');

      expect(regex.hasMatch('SPAM'), isTrue);
      expect(regex.hasMatch('spam'), isTrue);
    });
  });
}
