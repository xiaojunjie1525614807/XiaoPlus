import 'package:PiliPlus/models/video/study/japanese_study.dart';

/// Aligns ASR token timestamps with the text used by study mode.
///
/// Sentence splitting and DeepSeek grouping change punctuation and whitespace
/// but keep the spoken characters in order. Alignment therefore skips
/// punctuation and whitespace and maps the remaining characters back to the
/// original token timestamps.
abstract final class JapaneseStudyTiming {
  static final RegExp _specialToken = RegExp(r'<\|[^>]*\|>');
  static final RegExp _whitespace = RegExp(r'\s+');

  static const Set<String> _ignoredPunctuation = {
    '。',
    '、',
    '，',
    '．',
    ',',
    '.',
    '！',
    '？',
    '!',
    '?',
    '‼',
    '⁉',
    '…',
    '‥',
    '・',
    '：',
    '；',
    ':',
    ';',
    '「',
    '」',
    '『',
    '』',
    '（',
    '）',
    '(',
    ')',
    '【',
    '】',
    '[',
    ']',
    '〈',
    '〉',
    '《',
    '》',
    '“',
    '”',
    '‘',
    '’',
    '"',
    "'",
    '〜',
    '～',
  };

  /// Builds character-offset marks from local ASR token timestamps.
  ///
  /// Returns null when the token text cannot be matched to [text] exactly;
  /// callers then keep the old weight-based highlighting.
  static List<JapaneseTimingMark>? marksFromTokens({
    required String text,
    required List<String> tokens,
    required List<double> timestamps,
    Duration base = Duration.zero,
  }) {
    if (text.isEmpty || tokens.isEmpty || tokens.length != timestamps.length) {
      return null;
    }
    for (var i = 0; i < timestamps.length; i++) {
      final value = timestamps[i];
      if (!value.isFinite || value < 0) return null;
      if (i > 0 && value < timestamps[i - 1]) return null;
    }
    if (tokens.length > 1 && timestamps.last <= timestamps.first) {
      return null;
    }

    final textPositions = <int>[
      for (var i = 0; i < text.length; i++)
        if (text[i].trim().isNotEmpty) i,
    ];
    final marks = <JapaneseTimingMark>[];
    var textPosition = 0;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i]
          .replaceAll(_specialToken, '')
          .replaceAll('▁', '')
          .replaceAll('Ġ', '')
          .replaceAll(_whitespace, '');
      if (token.isEmpty) continue;
      if (textPosition + token.length > textPositions.length) return null;
      for (var j = 0; j < token.length; j++) {
        if (text[textPositions[textPosition + j]] != token[j]) return null;
      }
      final seconds = timestamps[i];
      if (!seconds.isFinite) return null;
      marks.add(
        JapaneseTimingMark(
          offset: textPositions[textPosition],
          time: base + Duration(microseconds: (seconds * 1000000).round()),
        ),
      );
      textPosition += token.length;
    }
    return textPosition == textPositions.length ? marks : null;
  }

  /// Maps timings from the original ASR cues onto the final grouped cues.
  ///
  /// The returned list matches [finalCues]. Each entry has the same length as
  /// the cue text and contains null for punctuation/whitespace and characters
  /// without timing.
  static List<List<Duration?>>? alignCharacters({
    required List<JapaneseSubtitleCue> timedSources,
    required List<JapaneseSubtitleCue> finalCues,
  }) {
    if (timedSources.isEmpty) return null;

    final timedCharacters = <({String char, Duration time})>[];
    for (final cue in timedSources) {
      final times = _characterTimes(cue);
      if (times == null) return null;
      for (var i = 0; i < cue.text.length; i++) {
        final char = cue.text[i];
        if (!_isAlignmentChar(char)) continue;
        final time = times[i];
        if (time == null) return null;
        timedCharacters.add((char: char, time: time));
      }
    }

    final result = <List<Duration?>>[];
    var sourceIndex = 0;
    for (final cue in finalCues) {
      final times = List<Duration?>.filled(cue.text.length, null);
      for (var i = 0; i < cue.text.length; i++) {
        final char = cue.text[i];
        if (!_isAlignmentChar(char)) continue;
        if (sourceIndex >= timedCharacters.length ||
            timedCharacters[sourceIndex].char != char) {
          return null;
        }
        times[i] = timedCharacters[sourceIndex].time;
        sourceIndex++;
      }
      result.add(times);
    }
    return sourceIndex == timedCharacters.length ? result : null;
  }

  /// Derives per-MeCab-token start times from per-character timings.
  static List<Duration?>? tokenStarts({
    required String text,
    required List<JapaneseToken> tokens,
    required List<Duration?> characterTimes,
  }) {
    if (text.isEmpty || characterTimes.length != text.length) return null;
    final starts = <Duration?>[];
    var cursor = 0;
    for (final token in tokens) {
      final surface = token.surface;
      final end = cursor + surface.length;
      if (end > text.length || text.substring(cursor, end) != surface) {
        return null;
      }
      Duration? time;
      for (var i = cursor; i < end; i++) {
        final value = characterTimes[i];
        if (value != null) {
          time = value;
          break;
        }
      }
      starts.add(time);
      cursor = end;
    }
    return cursor == text.length ? starts : null;
  }

  static List<Duration?>? _characterTimes(JapaneseSubtitleCue cue) {
    final marks = cue.timing;
    if (marks == null || marks.isEmpty) return null;
    final result = List<Duration?>.filled(cue.text.length, null);
    var markIndex = 0;
    Duration? current;
    for (var i = 0; i < cue.text.length; i++) {
      while (markIndex < marks.length && marks[markIndex].offset <= i) {
        current = marks[markIndex].time;
        markIndex++;
      }
      result[i] = current;
    }
    return result;
  }

  static bool _isAlignmentChar(String char) =>
      char.trim().isNotEmpty && !_ignoredPunctuation.contains(char);
}
