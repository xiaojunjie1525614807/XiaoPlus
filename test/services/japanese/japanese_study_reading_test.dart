import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:PiliPlus/services/japanese/japanese_study_reading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kana_kit/kana_kit.dart';

JapaneseToken _token(String surface, String reading, String pos) {
  return JapaneseToken(
    surface: surface,
    reading: reading,
    romaji: '',
    partOfSpeech: pos,
    partOfSpeechDetail: '',
    baseForm: surface,
    pronunciation: reading,
  );
}

void main() {
  test('chooses readings from context and keeps kanji as suggestions', () {
    final tokens = [
      _token('今日', 'こんにち', '名詞'),
      _token('は', 'は', '助詞'),
      _token('こと', 'こと', '名詞'),
      _token('明日', 'みょうにち', '名詞'),
    ];
    final result = JapaneseStudyReading.applySuggestions(
      tokens,
      const JapaneseReadingSuggestion(
        readings: {0: 'きょう', 1: 'わ', 2: 'こと', 3: 'あした'},
        kanji: {1: '葉', 2: '事', 3: '明日'},
      ),
    );

    expect(result[0].reading, 'きょう');
    expect(result[0].readingFromContext, isTrue);
    expect(result[0].romaji, const KanaKit().toRomaji('きょう'));
    expect(result[0].suggestedSurface, isNull);

    expect(result[1].reading, 'は');
    expect(result[1].suggestedSurface, isNull);

    expect(result[2].reading, 'こと');
    expect(result[2].suggestedSurface, '事');

    expect(result[2].surface, 'こと');
    expect(result[3].suggestedSurface, isNull);
    expect(result[3].reading, 'あした');
  });

  test('rejects readings that are not kana', () {
    final token = _token('今日', 'こんにち', '名詞');
    final result = JapaneseStudyReading.applySuggestions(
      [token],
      const JapaneseReadingSuggestion(readings: {0: '今日'}),
    );
    expect(result.single.reading, 'こんにち');
    expect(result.single.readingFromContext, isFalse);
    expect(JapaneseStudyReading.normalizeReading('キョウ'), 'きょう');
    expect(JapaneseStudyReading.normalizeReading('kyou'), isNull);
  });
}
