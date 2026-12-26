import 'package:PiliPlus/utils/keyword_allow_list.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('KeywordAllowList', () {
    test('allows everything when the list is empty', () {
      expect(KeywordAllowList('').allows('任意视频'), isTrue);
      expect(KeywordAllowList('   ').allows('任意视频'), isTrue);
    });

    test('allows a title that contains any configured keyword', () {
      final allowList = KeywordAllowList('原神 | 崩坏');

      expect(allowList.allows('原神新版本前瞻'), isTrue);
      expect(allowList.allows('崩坏3动画短片'), isTrue);
      expect(allowList.allows('星穹铁道'), isFalse);
    });

    test('ignores case and whitespace', () {
      final allowList = KeywordAllowList('  Minecraft | BLENDER ');

      expect(allowList.allows('minecraft survival'), isTrue);
      expect(allowList.allows('Blender 教程'), isTrue);
      expect(allowList.allows('Godot'), isFalse);
    });

    test('deduplicates repeated keywords', () {
      final allowList = KeywordAllowList('原神|原神');

      expect(allowList.keywords, ['原神']);
    });

    test('supports newline and full-width separators', () {
      final allowList = KeywordAllowList('原神\n崩坏｜星穹铁道');

      expect(allowList.allows('星穹铁道新角色'), isTrue);
      expect(allowList.allows('明日方舟'), isFalse);
    });

    test('always adds built-in recommendation keywords', () {
      final allowList = KeywordAllowList('', builtIn: ['AI', '日腐']);

      expect(allowList.allows('AI绘画'), isTrue);
      expect(allowList.allows('日腐动画'), isTrue);
      expect(allowList.allows('原神'), isFalse);
    });

    test('user keywords are appended to built-in keywords', () {
      final allowList = KeywordAllowList('原神', builtIn: ['AI', '日腐']);

      expect(allowList.allows('原神'), isTrue);
      expect(allowList.allows('AI'), isTrue);
      expect(allowList.allows('明日方舟'), isFalse);
    });
  });
}
