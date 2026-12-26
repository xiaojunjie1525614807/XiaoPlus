class JapaneseLocalAsrException implements Exception {
  const JapaneseLocalAsrException(this.message);

  final String message;

  @override
  String toString() => message;
}

class JapaneseLocalAsrCancelled implements Exception {
  const JapaneseLocalAsrCancelled();
}
