import 'package:PiliPlus/utils/filter_words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FilterWords', () {
    test('always applies the built-in forced words', () {
      final regex = FilterWords.compile('');

      expect(regex.hasMatch('普通标题'), isFalse);
      for (final word in [
        '中国',
        '辱',
        '美国',
        '港',
        '塌',
        '台湾',
        '台海',
        '臺灣',
        '臺海',
        '老日',
        '争议',
        '右',
        '扒',
        '瓜',
        '中美',
        '中韩',
        '两岸',
        'RH',
        'rh',
        'ru',
        '华',
        '底线',
        '翻车',
        '爱国',
        '基本盘',
        '盘盘',
        '旭',
        '军',
        '鬼子',
        '汉奸',
        '汉j',
        '汉jian',
        '爆',
        '歧视',
        '言论',
      ]) {
        expect(
          regex.hasMatch('前缀 $word 后缀'),
          isTrue,
          reason: '内置词 $word 应该生效',
        );
      }
    });

    test('standalone 中 or 美 no longer triggers filtering', () {
      final regex = FilterWords.compile('');

      expect(regex.hasMatch('居中'), isFalse);
      expect(regex.hasMatch('美好'), isFalse);
      expect(regex.hasMatch('中国'), isTrue);
      expect(regex.hasMatch('美国'), isTrue);
      expect(regex.hasMatch('舞台'), isFalse);
      expect(regex.hasMatch('盘点'), isFalse);
      expect(regex.hasMatch('台湾'), isTrue);
      expect(regex.hasMatch('台海'), isTrue);
      expect(regex.hasMatch('基本盘'), isTrue);
      expect(regex.hasMatch('盘盘'), isTrue);
      expect(regex.hasMatch('老爸'), isFalse);
      expect(regex.hasMatch('日语老师'), isFalse);
      expect(regex.hasMatch('中日'), isFalse);
      expect(regex.hasMatch('老日'), isTrue);
    });

    test('combines user patterns with the built-in words', () {
      final regex = FilterWords.compile('广告|推广');

      expect(regex.hasMatch('这是一条广告'), isTrue);
      expect(regex.hasMatch('普通标题'), isFalse);
      expect(regex.hasMatch('里面有台湾'), isTrue);
    });

    test('keeps the built-in words active when a user regex is invalid', () {
      final regex = FilterWords.compile('(');

      expect(regex.hasMatch('普通标题'), isFalse);
      expect(regex.hasMatch('里面有台湾'), isTrue);
    });

    test('remains case-insensitive by default', () {
      final regex = FilterWords.compile('spam');

      expect(regex.hasMatch('SPAM'), isTrue);
      expect(regex.hasMatch('spam'), isTrue);
    });

    test('checks forced words across multiple fields', () {
      expect(
        FilterWords.matchesBuiltInAny(['正常标题', 'UP名带中国']),
        isTrue,
      );
      expect(FilterWords.matchesBuiltInAny([null, '', '正常']), isFalse);
      expect(FilterWords.matchesBuiltIn('汉J'), isTrue);
    });

    test('reports the matched word, fields and context', () {
      final hits = FilterWords.findBuiltInHits([
        (field: '标题', text: '普通标题'),
        (
          field: '简介',
          text: '这套日本地理教学讲到中国四国地方，\n也提到中国。',
        ),
        (field: '标签', text: '老日'),
      ]);

      expect(
        hits.map((hit) => '${hit.field}:${hit.word}').toList(),
        ['简介:中国', '标签:老日'],
      );
      expect(hits.first.snippet, contains('中国四国地方'));
      expect(hits.first.snippet, isNot(contains('\n')));
    });
  });
}
