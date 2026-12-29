import 'package:PiliPlus/pages/video/widgets/keyword_filter_details.dart';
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
                word: '老',
                snippet: '日语老师',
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
    expect(find.text('命中「老」'), findsOneWidget);
    expect(find.textContaining('中国四国地方'), findsOneWidget);
  });
}
