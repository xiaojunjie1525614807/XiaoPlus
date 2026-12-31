import 'package:PiliPlus/pages/video/widgets/keyword_filter_details.dart';
import 'package:PiliPlus/utils/filter_audit.dart';
import 'package:PiliPlus/utils/filter_words.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the matched word and whose field it came from', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: KeywordFilterDetails(
            hits: [
              FilterWordHit(
                field: '标题',
                word: '中国',
                snippet: '…中国四国地方…',
              ),
              FilterWordHit(
                field: '标签',
                word: '老日',
                snippet: '老日字幕',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('关键词过滤详情'), findsOneWidget);
    expect(find.text('命中内置强制词 2 处'), findsOneWidget);
    expect(find.text('标题'), findsOneWidget);
    expect(find.text('命中「中国」'), findsOneWidget);
    expect(find.text('标签'), findsOneWidget);
    expect(find.text('命中「老日」'), findsOneWidget);
    expect(find.textContaining('中国四国地方'), findsOneWidget);
  });

  testWidgets('lists filtered items from all sources with keyword hits', (
    tester,
  ) async {
    FilterAudit.entries.value = const [
      FilterAuditEntry(
        source: '首页推荐',
        item: FilteredItemDetail(
          title: '谈到台湾的视频',
          hits: [
            FilterWordHit(
              field: '标题',
              word: '台湾',
              snippet: '视频标题',
            ),
          ],
        ),
      ),
    ];
    addTearDown(() => FilterAudit.entries.value = const []);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FilterAuditDetails(),
        ),
      ),
    );

    expect(find.text('关键词过滤详情'), findsOneWidget);
    expect(find.text('已过滤 1 条 · 命中关键词 1 处'), findsOneWidget);
    expect(find.text('首页推荐'), findsOneWidget);
    expect(find.text('谈到台湾的视频'), findsOneWidget);
    expect(find.text('命中「台湾」'), findsOneWidget);
    expect(find.text('标题'), findsOneWidget);
  });

  testWidgets('opens the attached video when a filtered item is tapped', (
    tester,
  ) async {
    FilterAudit.entries.value = const [
      FilterAuditEntry(
        source: '动态',
        item: FilteredItemDetail(
          title: '包含视频的动态',
          hits: [
            FilterWordHit(
              field: '视频标题',
              word: '老日',
              snippet: '老日字幕',
            ),
          ],
          video: FilteredVideoRef(
            bvid: 'BV1TEST',
            aid: 1,
            title: '视频标题',
            cover: 'https://example.invalid/cover.jpg',
          ),
        ),
      ),
    ];
    addTearDown(() => FilterAudit.entries.value = const []);

    FilterAuditEntry? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilterAuditDetails(
            onOpenEntry: (entry) async {
              opened = entry;
            },
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();

    expect(opened?.item.video?.bvid, 'BV1TEST');
  });
}
