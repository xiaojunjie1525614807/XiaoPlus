import 'package:PiliPlus/utils/filter_audit.dart';
import 'package:PiliPlus/utils/filter_words.dart';
import 'package:flutter_test/flutter_test.dart';

const _hit = FilterWordHit(
  field: '标题',
  word: '台湾',
  snippet: '谈到台湾',
);

void main() {
  tearDown(() {
    FilterAudit.onBatch = null;
    FilterAudit.clear();
  });

  test('batches and deduplicates filter hits before showing them', () async {
    var batches = 0;
    FilterAudit.onBatch = () => batches++;

    FilterAudit.record(
      source: '首页推荐',
      item: const FilteredItemDetail(title: '谈到台湾', hits: [_hit]),
    );
    FilterAudit.record(
      source: '首页推荐',
      item: const FilteredItemDetail(title: '谈到台湾', hits: [_hit]),
    );
    FilterAudit.record(
      source: '搜索',
      item: const FilteredItemDetail(title: '搜索到台湾', hits: [_hit]),
    );

    await Future<void>.delayed(const Duration(milliseconds: 350));

    expect(batches, 1);
    expect(
      FilterAudit.entries.value.map((e) => '${e.source}:${e.item.title}'),
      ['首页推荐:谈到台湾', '搜索:搜索到台湾'],
    );
  });

  test('records matchesPattern hits and clears when dismissed', () async {
    FilterAudit.onBatch = () {};

    expect(
      FilterAudit.matchesPattern(
        source: '搜索',
        title: '关于台湾',
        regExp: RegExp('台湾'),
        fields: const [(field: '标题', text: '关于台湾')],
      ),
      isTrue,
    );

    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(FilterAudit.entries.value.single.item.hits.single.word, '台湾');

    FilterAudit.clear();
    expect(FilterAudit.entries.value, isEmpty);
  });
}
