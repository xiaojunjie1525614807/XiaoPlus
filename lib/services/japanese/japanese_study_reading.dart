import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:kana_kit/kana_kit.dart';

/// Applies DeepSeek's context-based reading and kanji suggestions.
///
/// Original ASR words and token boundaries stay intact. A suggested kanji
/// spelling is stored alongside the original token for display as an
/// alternative, rather than silently replacing the recognized text.
abstract final class JapaneseStudyReading {
  static const KanaKit _kanaKit = KanaKit();
  static final RegExp _kanaOnly = RegExp(
    r'^[\u3040-\u309F\u30A0-\u30FF\u30FC\u309D\u309E\u30FB]+$',
  );
  static final RegExp _whitespace = RegExp(r'\s');

  static const Set<String> _kanjiSuggestionPos = {
    '名詞',
    '動詞',
    '形容詞',
    '形容動詞',
    '副詞',
    '連体詞',
    '接頭詞',
  };

  static String? normalizeReading(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (!_kanaOnly.hasMatch(trimmed)) return null;
    return _kanaKit.toHiragana(trimmed);
  }

  static List<JapaneseToken> applySuggestions(
    List<JapaneseToken> tokens,
    JapaneseReadingSuggestion? suggestion,
  ) {
    if (suggestion == null || suggestion.isEmpty) return tokens;
    final updated = <JapaneseToken>[];
    for (var i = 0; i < tokens.length; i++) {
      var token = tokens[i];
      final reading = normalizeReading(suggestion.readings[i]);
      if (token.hasKanji && reading != null && reading != token.reading) {
        token = token.copyWith(
          reading: reading,
          pronunciation: reading,
          romaji: _kanaKit.toRomaji(reading),
          readingFromContext: true,
        );
      }
      final suggested = suggestion.kanji[i]?.trim() ?? '';
      if (suggested.isNotEmpty &&
          suggested != token.surface &&
          !_whitespace.hasMatch(suggested) &&
          JapaneseToken.containsKanji(suggested) &&
          _kanjiSuggestionPos.contains(token.partOfSpeech)) {
        token = token.copyWith(suggestedSurface: suggested);
      }
      updated.add(token);
    }
    return updated;
  }
}
