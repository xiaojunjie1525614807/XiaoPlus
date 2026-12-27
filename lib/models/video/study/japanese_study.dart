/// Data model for the Japanese subtitle study mode.
///
/// The raw subtitle cue is kept separate from [JapaneseStudyLine] because
/// translation tracks are also represented as [JapaneseSubtitleCue]s while
/// aligning them with the source lines.
class JapaneseTimingMark {
  const JapaneseTimingMark({required this.offset, required this.time});

  /// UTF-16 offset of the first character this timing applies to.
  final int offset;

  /// Absolute playback time at which [offset] starts.
  final Duration time;
}

class JapaneseSubtitleCue {
  const JapaneseSubtitleCue({
    required this.start,
    required this.end,
    required this.text,
    this.timing,
  });

  final Duration start;
  final Duration end;
  final String text;

  /// Optional token-start timings for ASR results that expose them.
  final List<JapaneseTimingMark>? timing;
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
    this.suggestedSurface,
    this.readingFromContext = false,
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

  /// A kanji spelling suggested by DeepSeek for the surrounding sentence.
  ///
  /// The original recognized [surface] is kept for display and timing; this is
  /// only a suggestion.
  final String? suggestedSurface;

  /// Whether [reading] was chosen by DeepSeek from the sentence context.
  final bool readingFromContext;

  static final RegExp _kanjiPattern = RegExp(
    r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF々〆]',
  );

  static bool containsKanji(String text) => _kanjiPattern.hasMatch(text);

  JapaneseToken copyWith({
    String? reading,
    String? romaji,
    String? pronunciation,
    String? suggestedSurface,
    bool? readingFromContext,
  }) {
    return JapaneseToken(
      surface: surface,
      reading: reading ?? this.reading,
      romaji: romaji ?? this.romaji,
      partOfSpeech: partOfSpeech,
      partOfSpeechDetail: partOfSpeechDetail,
      baseForm: baseForm,
      pronunciation: pronunciation ?? this.pronunciation,
      suggestedSurface: suggestedSurface ?? this.suggestedSurface,
      readingFromContext: readingFromContext ?? this.readingFromContext,
    );
  }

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

  static String shortPosLabel(String partOfSpeech) => switch (partOfSpeech) {
    '名詞' => '名',
    '動詞' => '动',
    '形容詞' => '形',
    '形容動詞' => '形动',
    '副詞' => '副',
    '助詞' => '助',
    '助動詞' => '助动',
    '連体詞' => '连体',
    '接続詞' => '接续',
    '感動詞' => '感叹',
    '接頭詞' => '接头',
    'フィラー' => '填',
    '記号' => '',
    _ => partOfSpeech,
  };

  /// Compact label for the inline annotation under each token.
  String get partOfSpeechShortLabel => shortPosLabel(partOfSpeech);
}

/// A subtitle line after tokenization and (optional) translation.
class JapaneseStudyLine {
  const JapaneseStudyLine({
    required this.start,
    required this.end,
    required this.text,
    required this.tokens,
    this.tokenStarts,
    this.translation,
    this.grammarNote,
  });

  final Duration start;
  final Duration end;
  final String text;
  final List<JapaneseToken> tokens;

  /// Per-token start times when the ASR model exposed token timestamps.
  ///
  /// Entries match [tokens] by index and are null for tokens without timing
  /// (for example punctuation before the first recognized token).
  final List<Duration?>? tokenStarts;
  final String? translation;
  final String? grammarNote;
}
