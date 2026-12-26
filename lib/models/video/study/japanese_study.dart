/// Data model for the Japanese subtitle study mode.
///
/// The raw subtitle cue is kept separate from [JapaneseStudyLine] because
/// translation tracks are also represented as [JapaneseSubtitleCue]s while
/// aligning them with the source lines.
class JapaneseSubtitleCue {
  const JapaneseSubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}

/// One morpheme produced by the Japanese morphological analyzer.
class JapaneseToken {
  const JapaneseToken({
    required this.surface,
    required this.reading,
    required this.romaji,
    required this.partOfSpeech,
    required this.partOfSpeechDetail,
    required this.baseForm,
    required this.pronunciation,
  });

  /// Text as it appears in the subtitle.
  final String surface;

  /// Reading converted to hiragana. Empty for punctuation or unknown words.
  final String reading;

  /// Hepburn-style romanization of [reading].
  final String romaji;

  /// Major part of speech (名詞, 動詞, 助詞, ...).
  final String partOfSpeech;

  /// Fine-grained part of speech (一般, 格助詞, ...).
  final String partOfSpeechDetail;

  /// Dictionary form. Falls back to [surface] when unavailable.
  final String baseForm;

  final String pronunciation;

  static final RegExp _kanjiPattern = RegExp(
    r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF々〆]',
  );

  static bool containsKanji(String text) => _kanjiPattern.hasMatch(text);

  bool get hasKanji => containsKanji(surface);

  bool get isSymbol => partOfSpeech == '記号';

  /// Furigana shown above the token. Tokens written in kana alone do not need
  /// a reading annotation.
  String get ruby => hasKanji ? reading : '';

  String get partOfSpeechLabel {
    if (partOfSpeechDetail.isEmpty ||
        partOfSpeechDetail == '*' ||
        partOfSpeechDetail == partOfSpeech) {
      return partOfSpeech;
    }
    return '$partOfSpeech · $partOfSpeechDetail';
  }
}

/// A subtitle line after tokenization and (optional) translation.
class JapaneseStudyLine {
  const JapaneseStudyLine({
    required this.start,
    required this.end,
    required this.text,
    required this.tokens,
    this.translation,
  });

  final Duration start;
  final Duration end;
  final String text;
  final List<JapaneseToken> tokens;
  final String? translation;
}
