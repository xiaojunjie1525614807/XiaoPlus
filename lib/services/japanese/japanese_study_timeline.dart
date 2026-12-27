import 'dart:math' as math;

import 'package:PiliPlus/models/video/study/japanese_study.dart';

/// Splits recognized Japanese speech into sentence-sized study lines and maps
/// playback time to individual MeCab tokens.
///
/// Local ASR models that expose token timestamps provide per-word starts for
/// the highlight. Older caches, Moonshine, and the cloud ASR response have no
/// token timings; for those, timing is distributed inside each recognized cue
/// by speech weight (roughly mora count) as an approximation.
abstract final class JapaneseStudyTimeline {
  static const int maxSegmentCharacters = 48;
  static const int _minClauseCharacters = 8;

  static const Set<String> _openingBrackets = {
    '「',
    '『',
    '（',
    '(',
    '【',
    '[',
    '〈',
    '《',
    '“',
  };
  static const Set<String> _closingBrackets = {
    '」',
    '』',
    '）',
    ')',
    '】',
    ']',
    '〉',
    '》',
    '”',
  };
  static const Set<String> _terminalMarks = {
    '。',
    '．',
    '！',
    '？',
    '!',
    '?',
    '‼',
    '⁉',
  };
  static const Set<String> _commaMarks = {'、', '，', ','};
  static const Set<String> _ellipsisMarks = {'…', '‥'};
  static const String _smallKana = 'ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵヶ';

  /// Splits every cue into sentence-sized cues while keeping the original
  /// time range continuous.
  static List<JapaneseSubtitleCue> splitCues(
    Iterable<JapaneseSubtitleCue> cues,
  ) {
    final result = <JapaneseSubtitleCue>[];
    for (final cue in cues) {
      result.addAll(splitCue(cue));
    }
    return result;
  }

  static List<JapaneseSubtitleCue> splitCue(JapaneseSubtitleCue cue) {
    return _buildCueSegments(cue, splitText(cue.text));
  }

  /// Rebuilds one cue as the sentence pieces returned by DeepSeek.
  ///
  /// Only boundaries are added: the words and punctuation must reconstruct the
  /// original ASR cue. If anything else changed, the cue is left untouched.
  static List<JapaneseSubtitleCue> splitCueBySegments(
    JapaneseSubtitleCue cue,
    List<String> segments,
  ) {
    final pieces = [
      for (final segment in segments)
        if (segment.trim().isNotEmpty) segment.trim(),
    ];
    if (pieces.length < 2) return [cue];
    if (_withoutWhitespace(pieces.join()) != _withoutWhitespace(cue.text)) {
      return [cue];
    }
    return _buildCueSegments(cue, pieces);
  }

  /// Expands each cue with the sentence pieces returned by [splitCueBySegments].
  ///
  /// Cues without a cached segmentation are kept unchanged. This is shared by
  /// the study controller and the local cache inspector so both reconstruct the
  /// same DeepSeek cache key.
  static List<JapaneseSubtitleCue> applySegments(
    List<JapaneseSubtitleCue> sourceCues,
    Map<int, List<String>> segments,
  ) {
    final expanded = <JapaneseSubtitleCue>[];
    for (var i = 0; i < sourceCues.length; i++) {
      final parts = segments[i];
      if (parts == null || parts.isEmpty) {
        expanded.add(sourceCues[i]);
      } else {
        expanded.addAll(splitCueBySegments(sourceCues[i], parts));
      }
    }
    return expanded;
  }

  /// Merges consecutive sentence pieces into one study line per grammar
  /// sentence.
  ///
  /// [groups] contains indexes into [sourceCues]. Every index must appear
  /// exactly once, in order. If the model returned an invalid grouping, the
  /// original pieces are kept unchanged.
  static List<JapaneseSubtitleCue> applySentenceGroups(
    List<JapaneseSubtitleCue> sourceCues,
    List<List<int>> groups,
  ) {
    if (groups.isEmpty || sourceCues.isEmpty) return sourceCues;
    final result = <JapaneseSubtitleCue>[];
    var cursor = 0;
    for (final group in groups) {
      if (group.isEmpty) return sourceCues;
      final pieces = <JapaneseSubtitleCue>[];
      for (final index in group) {
        if (index != cursor || index < 0 || index >= sourceCues.length) {
          return sourceCues;
        }
        pieces.add(sourceCues[index]);
        cursor++;
      }
      if (pieces.length == 1) {
        result.add(pieces.single);
      } else {
        result.add(
          JapaneseSubtitleCue(
            start: pieces.first.start,
            end: pieces.last.end,
            text: pieces.map((piece) => piece.text).join(),
          ),
        );
      }
    }
    return cursor == sourceCues.length ? result : sourceCues;
  }

  /// Replaces a sentence-ending period that ended up inside one grouped
  /// grammar sentence with a comma.
  ///
  /// Local ASR models sometimes guess a sentence end at a pause. The grouping
  /// pass can then confirm that the surrounding pieces are one sentence, so
  /// those interior periods are display artifacts. Periods inside brackets or
  /// quotes are left alone, and a final period is kept as the sentence end.
  ///
  /// This runs after the analysis cache key is computed, so it does not by
  /// itself force DeepSeek to re-analyze already-cached videos.
  static List<JapaneseSubtitleCue> replaceInteriorPeriods(
    Iterable<JapaneseSubtitleCue> cues,
  ) {
    final result = <JapaneseSubtitleCue>[];
    for (final cue in cues) {
      final text = cue.text;
      final buffer = StringBuffer();
      var bracketDepth = 0;
      var changed = false;

      for (var i = 0; i < text.length; i++) {
        final ch = text[i];
        if (_openingBrackets.contains(ch)) bracketDepth++;

        var next = i + 1;
        while (next < text.length) {
          final nextChar = text[next];
          if (nextChar.trim().isNotEmpty &&
              !_closingBrackets.contains(nextChar)) {
            break;
          }
          next++;
        }
        final atEnd = next >= text.length;
        final nextChar = atEnd ? '' : text[next];
        final isPeriod = ch == '。' || ch == '．';
        final nextIsPunctuation =
            _terminalMarks.contains(nextChar) ||
            _commaMarks.contains(nextChar) ||
            _ellipsisMarks.contains(nextChar);
        if (isPeriod && bracketDepth == 0 && !atEnd && !nextIsPunctuation) {
          buffer.write('、');
          changed = true;
        } else {
          buffer.write(ch);
        }

        if (_closingBrackets.contains(ch)) {
          bracketDepth = math.max(0, bracketDepth - 1);
        }
      }

      result.add(
        changed
            ? JapaneseSubtitleCue(
                start: cue.start,
                end: cue.end,
                text: buffer.toString(),
              )
            : cue,
      );
    }
    return result;
  }

  static List<JapaneseSubtitleCue> _buildCueSegments(
    JapaneseSubtitleCue cue,
    List<String> pieces,
  ) {
    if (pieces.isEmpty) return const [];
    if (pieces.length == 1) {
      final text = pieces.single;
      if (text == cue.text) return [cue];
      return [
        JapaneseSubtitleCue(start: cue.start, end: cue.end, text: text),
      ];
    }

    final weights = [for (final piece in pieces) textWeight(piece)];
    final totalWeight = weights.fold<double>(0, (sum, weight) => sum + weight);
    final startUs = cue.start.inMicroseconds;
    final endUs = cue.end.inMicroseconds;
    final durationUs = math.max(0, endUs - startUs);
    final result = <JapaneseSubtitleCue>[];
    var cumulativeWeight = 0.0;
    var previousEndUs = startUs;

    for (var i = 0; i < pieces.length; i++) {
      cumulativeWeight += weights[i];
      var pieceEndUs = i == pieces.length - 1
          ? endUs
          : startUs + (durationUs * cumulativeWeight / totalWeight).round();
      if (pieceEndUs <= previousEndUs) {
        pieceEndUs = math.min(
          endUs,
          previousEndUs + math.max(1, durationUs ~/ pieces.length),
        );
      }
      result.add(
        JapaneseSubtitleCue(
          start: Duration(microseconds: previousEndUs),
          end: Duration(microseconds: pieceEndUs),
          text: pieces[i],
        ),
      );
      previousEndUs = pieceEndUs;
    }
    return result;
  }

  static String _withoutWhitespace(String value) =>
      value.replaceAll(RegExp(r'\s+'), '');

  /// Whether a long ASR cue has no sentence-ending mark at all.
  ///
  /// The local splitter can only use punctuation and quote changes. Moonshine
  /// sometimes returns a long, completely unpunctuated utterance; those cues
  /// need semantic sentence boundaries before they can be shown as study
  /// lines.
  static bool needsSegmentation(String text, {int minLength = 20}) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= minLength) return false;
    for (final rune in normalized.runes) {
      if (_terminalMarks.contains(String.fromCharCode(rune))) return false;
    }
    return true;
  }

  /// Splits raw ASR or subtitle text at sentence boundaries and at very long
  /// comma-delimited clauses.
  static List<String> splitText(String text) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return const [];

    final pieces = <String>[];
    final buffer = StringBuffer();
    var bracketDepth = 0;

    void flush() {
      final piece = buffer.toString().trim();
      if (piece.isNotEmpty) pieces.addAll(_splitLongClause(piece));
      buffer.clear();
    }

    var i = 0;
    while (i < normalized.length) {
      final ch = normalized[i];
      final isClosing = _closingBrackets.contains(ch);

      // A change of speaker within one ASR cue is usually written as
      // 「...」「...」 without a full stop between the quotes.
      if (isClosing) {
        var next = i + 1;
        while (next < normalized.length && normalized[next] == ' ') {
          next++;
        }
        if (next < normalized.length &&
            _openingBrackets.contains(normalized[next])) {
          buffer.write(ch);
          bracketDepth = math.max(0, bracketDepth - 1);
          flush();
          i = next;
          continue;
        }
      }

      buffer.write(ch);
      if (_openingBrackets.contains(ch)) {
        bracketDepth++;
      } else if (isClosing) {
        bracketDepth = math.max(0, bracketDepth - 1);
      }

      if (_terminalMarks.contains(ch)) {
        final terminalDepth = bracketDepth;
        // Keep repeated marks and closing quotes attached to this sentence.
        while (i + 1 < normalized.length) {
          final next = normalized[i + 1];
          if (_terminalMarks.contains(next)) {
            i++;
            buffer.write(next);
          } else if (_closingBrackets.contains(next)) {
            i++;
            buffer.write(next);
            bracketDepth = math.max(0, bracketDepth - 1);
          } else {
            break;
          }
        }

        var nextIndex = i + 1;
        while (nextIndex < normalized.length && normalized[nextIndex] == ' ') {
          nextIndex++;
        }
        final next = nextIndex < normalized.length
            ? normalized[nextIndex]
            : null;
        // A question mark inside 「...？」 followed by a quoting verb (と/って)
        // is not the end of the whole sentence. Only cut inside brackets when
        // the quote itself is the end or a new quote follows.
        final boundary =
            next == null ||
            terminalDepth == 0 ||
            _openingBrackets.contains(next);
        if (boundary) {
          flush();
          i = nextIndex;
          continue;
        }
      }

      i++;
    }
    flush();
    return pieces;
  }

  /// Rough relative duration of a text fragment, including a little extra
  /// weight for pauses at commas and full stops.
  static double textWeight(String text) {
    var weight = 0.0;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) continue;
      if (_openingBrackets.contains(ch) || _closingBrackets.contains(ch)) {
        continue;
      }
      if (_commaMarks.contains(ch)) {
        weight += 0.6;
      } else if (_terminalMarks.contains(ch)) {
        weight += 1.2;
      } else if (_ellipsisMarks.contains(ch)) {
        weight += 0.8;
      } else {
        weight += 1;
      }
    }
    return weight <= 0 ? 1 : weight;
  }

  /// Returns the token being spoken at [position] within [line].
  ///
  /// Punctuation is never highlighted. During a pause the previous spoken
  /// token remains active instead of making the highlight flicker off.
  ///
  /// One ASR token is sometimes split into several MeCab tokens, for example
  /// 「ました」 becomes 「まし」 and 「た」. Those tokens share the same start
  /// time in [JapaneseStudyLine.tokenStarts]. Spread a shared start over the
  /// time until the next timestamp so every token can become active.
  static int tokenIndexAt({
    required JapaneseStudyLine line,
    required Duration position,
  }) {
    final tokens = line.tokens;
    if (tokens.isEmpty || position < line.start) return -1;
    final tokenStarts = _resolvedTokenStarts(line);
    if (tokenStarts != null &&
        tokenStarts.length == tokens.length &&
        tokenStarts.any((time) => time != null)) {
      Duration? latestStart;
      var active = -1;
      for (var i = 0; i < tokens.length; i++) {
        final start = tokenStarts[i];
        if (start == null || start > position || tokens[i].isSymbol) {
          continue;
        }
        if (latestStart == null || start > latestStart) {
          active = i;
          latestStart = start;
        }
      }
      return active;
    }

    final weights = [for (final token in tokens) _tokenWeight(token)];
    final totalWeight = weights.fold<double>(0, (sum, weight) => sum + weight);
    final durationUs = math.max(
      0,
      line.end.inMicroseconds - line.start.inMicroseconds,
    );

    var firstSpoken = -1;
    var active = -1;
    var cumulative = 0.0;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (!token.isSymbol && firstSpoken < 0) firstSpoken = i;
      if (totalWeight > 0 && durationUs > 0) {
        final tokenStartUs =
            line.start.inMicroseconds +
            (durationUs * cumulative / totalWeight).round();
        if (position.inMicroseconds >= tokenStartUs && !token.isSymbol) {
          active = i;
        }
      }
      cumulative += weights[i];
    }
    if (active >= 0) return active;
    return position < line.end ? firstSpoken : -1;
  }

  static List<Duration?>? _resolvedTokenStarts(JapaneseStudyLine line) {
    final starts = line.tokenStarts;
    final tokens = line.tokens;
    if (starts == null || starts.length != tokens.length) return null;

    final result = List<Duration?>.from(starts);
    var cursor = 0;
    while (cursor < starts.length) {
      final start = starts[cursor];
      if (start == null) {
        cursor++;
        continue;
      }
      var groupEnd = cursor + 1;
      while (groupEnd < starts.length && starts[groupEnd] == start) {
        groupEnd++;
      }
      if (groupEnd - cursor > 1) {
        Duration? nextStart;
        for (var i = groupEnd; i < starts.length; i++) {
          final value = starts[i];
          if (value != null && value > start) {
            nextStart = value;
            break;
          }
        }
        final end = nextStart ?? line.end;
        if (end > start) {
          final weights = <double>[
            for (var i = cursor; i < groupEnd; i++) _tokenWeight(tokens[i]),
          ];
          final totalWeight = weights.fold<double>(
            0,
            (sum, weight) => sum + weight,
          );
          if (totalWeight > 0) {
            final durationUs = end.inMicroseconds - start.inMicroseconds;
            var elapsedWeight = 0.0;
            for (var i = cursor; i < groupEnd; i++) {
              result[i] =
                  start +
                  Duration(
                    microseconds: (durationUs * elapsedWeight / totalWeight)
                        .round(),
                  );
              elapsedWeight += weights[i - cursor];
            }
          }
        }
      }
      cursor = groupEnd;
    }
    return result;
  }

  static List<String> _splitLongClause(String piece) {
    if (piece.length <= maxSegmentCharacters) return [piece];

    final result = <String>[];
    var start = 0;
    while (piece.length - start > maxSegmentCharacters) {
      final windowEnd = math.min(
        start + maxSegmentCharacters,
        piece.length,
      );
      var cut = -1;
      for (var i = windowEnd - 1; i >= start + _minClauseCharacters; i--) {
        if (_commaMarks.contains(piece[i])) {
          cut = i;
          break;
        }
      }
      if (cut < 0) break;
      final part = piece.substring(start, cut + 1).trim();
      if (part.isNotEmpty) result.add(part);
      start = cut + 1;
    }
    final tail = piece.substring(start).trim();
    if (tail.isNotEmpty) result.add(tail);
    return result;
  }

  static double _tokenWeight(JapaneseToken token) {
    if (token.isSymbol) {
      final surface = token.surface;
      if (_openingBrackets.contains(surface) ||
          _closingBrackets.contains(surface)) {
        return 0;
      }
      if (_commaMarks.contains(surface)) return 0.6;
      if (_terminalMarks.contains(surface)) return 1.2;
      if (_ellipsisMarks.contains(surface)) return 0.8;
      return 0.2;
    }

    final reading = token.reading.isNotEmpty ? token.reading : token.surface;
    var mora = 0.0;
    for (final rune in reading.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty || _smallKana.contains(ch)) continue;
      if (_commaMarks.contains(ch)) {
        mora += 0.6;
      } else if (_terminalMarks.contains(ch)) {
        mora += 1.2;
      } else if (_ellipsisMarks.contains(ch)) {
        mora += 0.8;
      } else if (!_openingBrackets.contains(ch) &&
          !_closingBrackets.contains(ch)) {
        mora += 1;
      }
    }
    return mora <= 0 ? 1 : mora;
  }
}
