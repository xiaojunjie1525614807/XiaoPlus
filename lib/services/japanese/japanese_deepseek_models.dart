class JapaneseDeepSeekAnalysis {
  const JapaneseDeepSeekAnalysis({
    required this.translations,
    required this.grammarNotes,
  });

  final Map<int, String> translations;
  final Map<int, String> grammarNotes;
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
