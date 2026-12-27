import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/pages/video/study/widgets/japanese_study_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

JapaneseToken _token(String surface, String reading, String pos) {
  return JapaneseToken(
    surface: surface,
    reading: reading,
    romaji: '',
    partOfSpeech: pos,
    partOfSpeechDetail: '',
    baseForm: surface,
    pronunciation: '',
  );
}

void main() {
  testWidgets('the active token follows playback position', (tester) async {
    final activeToken = 0.obs;
    final line = JapaneseStudyLine(
      start: const Duration(seconds: 1),
      end: const Duration(seconds: 3),
      text: '今日は',
      tokens: [
        _token('今日', 'きょう', '名詞'),
        _token('は', 'は', '助詞'),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JapaneseStudyLineView(
            line: line,
            highlighted: true,
            liveTokenIndex: activeToken,
            showFurigana: false,
            showRomaji: false,
            showPosColors: true,
            showTranslation: false,
            showGrammar: false,
          ),
        ),
      ),
    );

    Text tokenText(String text) => tester.widget<Text>(find.text(text));

    expect(tokenText('今日').style?.fontWeight, FontWeight.w700);
    expect(tokenText('は').style?.fontWeight, FontWeight.w500);

    activeToken.value = 1;
    await tester.pump();

    expect(tokenText('今日').style?.fontWeight, FontWeight.w500);
    expect(tokenText('は').style?.fontWeight, FontWeight.w700);
  });

  testWidgets('shows a kanji suggestion without replacing the word', (
    tester,
  ) async {
    final line = JapaneseStudyLine(
      start: Duration.zero,
      end: const Duration(seconds: 1),
      text: 'こと',
      tokens: [
        _token('こと', 'こと', '名詞').copyWith(suggestedSurface: '事'),
      ],
    );
    Widget build({required bool showSuggestions}) {
      return MaterialApp(
        home: Scaffold(
          body: JapaneseStudyLineView(
            line: line,
            highlighted: false,
            showFurigana: false,
            showRomaji: false,
            showPosColors: false,
            showTranslation: false,
            showSuggestions: showSuggestions,
          ),
        ),
      );
    }

    await tester.pumpWidget(build(showSuggestions: true));
    expect(find.text('こと'), findsOneWidget);
    expect(find.textContaining('こと → 事'), findsOneWidget);

    await tester.pumpWidget(build(showSuggestions: false));
    expect(find.text('こと'), findsOneWidget);
    expect(find.textContaining('AI 汉字建议'), findsNothing);
  });
}
