import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_morph_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mecab_for_flutter/mecab_for_flutter.dart';

TokenNode _node(String surface, List<String> features) {
  return TokenNode('$surface\t${features.join(',')}');
}

void main() {
  group('MeCab token conversion', () {
    test('keeps surface, part of speech, reading and base form', () {
      final token = JapaneseMorphAnalyzer.tokenFromNode(
        _node('話題作', ['名詞', '一般', '*', '*', '*', '*', '話題', 'ワダイ', 'ワダイ']),
      );
      expect(token, isNotNull);
      expect(token!.surface, '話題作');
      expect(token.partOfSpeech, '名詞');
      expect(token.partOfSpeechDetail, '一般');
      expect(token.baseForm, '話題');
      expect(token.reading, 'わだい');
      expect(token.romaji, 'wadai');
      expect(token.hasKanji, isTrue);
      expect(token.ruby, 'わだい');
    });

    test('does not show furigana above kana-only words', () {
      final token = JapaneseMorphAnalyzer.tokenFromNode(
        _node('この', ['連体詞', '*', '*', '*', '*', '*', 'この', 'コノ', 'コノ']),
      );
      expect(token, isNotNull);
      expect(token!.hasKanji, isFalse);
      expect(token.ruby, isEmpty);
      expect(token.romaji, 'kono');
    });

    test('uses pronunciation for particles when romanizing', () {
      final token = JapaneseMorphAnalyzer.tokenFromNode(
        _node('は', ['助詞', '係助詞', '*', '*', '*', '*', 'は', 'ハ', 'ワ']),
      );
      expect(token, isNotNull);
      expect(token!.reading, 'は');
      expect(token.romaji, 'wa');
    });

    test('drops EOS and punctuation annotations', () {
      expect(
        JapaneseMorphAnalyzer.tokenFromNode(TokenNode('EOS')),
        isNull,
      );
      final token = JapaneseMorphAnalyzer.tokenFromNode(
        _node('。', ['記号', '句点', '*', '*', '*', '*', '。', '。', '。']),
      );
      expect(token, isNotNull);
      expect(token!.isSymbol, isTrue);
      expect(token.reading, isEmpty);
      expect(token.romaji, isEmpty);
      expect(token.partOfSpeechLabel, '記号 · 句点');
    });

    test('falls back to the surface when the base form is missing', () {
      final token = JapaneseMorphAnalyzer.tokenFromNode(
        TokenNode('未知語'),
      );
      expect(token, isNotNull);
      expect(token!.baseForm, '未知語');
      expect(token.reading, isEmpty);
      expect(token.romaji, isEmpty);
    });
  });

  group('JapaneseToken', () {
    test('detects kanji', () {
      expect(JapaneseToken.containsKanji('仮名'), isTrue);
      expect(JapaneseToken.containsKanji('かな'), isFalse);
      expect(JapaneseToken.containsKanji('ABC'), isFalse);
    });
  });
}
