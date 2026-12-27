class JapaneseDeepSeekAnalysis {
  const JapaneseDeepSeekAnalysis({
    required this.translations,
    required this.grammarNotes,
  });

  final Map<int, String> translations;
  final Map<int, String> grammarNotes;
}

class JapaneseReadingTokenInput {
  const JapaneseReadingTokenInput({
    required this.index,
    required this.text,
    required this.reading,
    required this.partOfSpeech,
  });

  final int index;
  final String text;
  final String reading;
  final String partOfSpeech;

  Map<String, Object> toJson() => {
    'i': index,
    'text': text,
    'reading': reading,
    'pos': partOfSpeech,
  };
}

class JapaneseReadingInput {
  const JapaneseReadingInput({
    required this.id,
    required this.text,
    required this.tokens,
  });

  final int id;
  final String text;
  final List<JapaneseReadingTokenInput> tokens;

  Map<String, Object> toJson() => {
    'id': id,
    'text': text,
    'tokens': [for (final token in tokens) token.toJson()],
  };
}

/// Context-based reading and kanji suggestions for one study line.
class JapaneseReadingSuggestion {
  const JapaneseReadingSuggestion({
    this.readings = const {},
    this.kanji = const {},
  });

  /// Token index -> kana reading.
  final Map<int, String> readings;

  /// Token index -> suggested kanji spelling.
  final Map<int, String> kanji;

  bool get isEmpty => readings.isEmpty && kanji.isEmpty;
}

class JapaneseDeepSeekException implements Exception {
  const JapaneseDeepSeekException(
    this.message, {
    this.statusCode,
    this.retryable = false,
  });

  final String message;
  final int? statusCode;
  final bool retryable;

  @override
  String toString() => message;
}

class JapaneseDeepSeekCancelled implements Exception {
  const JapaneseDeepSeekCancelled();
}
