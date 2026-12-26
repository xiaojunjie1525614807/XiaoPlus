import 'package:PiliPlus/utils/search_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => SearchFilter.update(RegExp('')));

  test('blocks results matching any keyword', () {
    SearchFilter.update(RegExp('测试|广告', caseSensitive: false));
    expect(SearchFilter.isBlockedAny(['这是测试视频']), isTrue);
    expect(SearchFilter.isBlockedAny(['带有广告的视频']), isTrue);
    expect(SearchFilter.isBlockedAny(['正常视频']), isFalse);
    expect(SearchFilter.isBlockedAny([null, '']), isFalse);
  });

  test('is disabled when the keyword rule is empty', () {
    SearchFilter.update(RegExp(''));
    expect(SearchFilter.enableFilter, isFalse);
    expect(SearchFilter.isBlockedAny(['任何内容']), isFalse);
  });
}
