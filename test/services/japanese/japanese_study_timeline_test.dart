import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timeline.dart';
import 'package:flutter_test/flutter_test.dart';

JapaneseToken _token(String surface, String reading, String pos) {
  return JapaneseToken(
    surface: surface,
    reading: reading,
    romaji: '',
    partOfSpeech: pos,
    partOfSpeechDetail: '',
    baseForm: surface,
    pronunciation: '',
  );
}

JapaneseSubtitleCue _cue(int startMs, int endMs, String text) {
  return JapaneseSubtitleCue(
    start: Duration(milliseconds: startMs),
    end: Duration(milliseconds: endMs),
    text: text,
  );
}

void main() {
  group('sentence splitting', () {
    test('splits dialogue turns without punctuation between quotes', () {
      expect(
        JapaneseStudyTimeline.splitText(
          '「相変わらず耐えないね君は」「ドンクソ男MCのも楽じゃね？」',
        ),
        ['「相変わらず耐えないね君は」', '「ドンクソ男MCのも楽じゃね？」'],
      );
    });

    test('keeps a quoted sentence together with its quoting verb', () {
      expect(
        JapaneseStudyTimeline.splitText('「大丈夫？」と聞いた。'),
        ['「大丈夫？」と聞いた。'],
      );
    });

    test('splits at Japanese sentence punctuation', () {
      expect(
        JapaneseStudyTimeline.splitText('今日は晴れです。明日は雨です！'),
        ['今日は晴れです。', '明日は雨です！'],
      );
    });

    test('breaks a very long comma-delimited clause', () {
      final long = '${'あ' * 30}、${'い' * 30}';
      final pieces = JapaneseStudyTimeline.splitText(long);
      expect(pieces, hasLength(2));
      expect(pieces.first.endsWith('、'), isTrue);
      expect(
        pieces.every(
          (piece) => piece.length <= JapaneseStudyTimeline.maxSegmentCharacters,
        ),
        isTrue,
      );
    });

    test('keeps cue boundaries continuous when splitting inside a cue', () {
      final split = JapaneseStudyTimeline.splitCue(
        _cue(1000, 5000, '最初です。次です。最後です。'),
      );
      expect(split, hasLength(3));
      expect(split.first.start, const Duration(milliseconds: 1000));
      expect(split.last.end, const Duration(milliseconds: 5000));
      for (var i = 1; i < split.length; i++) {
        expect(split[i].start, split[i - 1].end);
        expect(split[i].end, greaterThan(split[i].start));
      }
    });

    test('keeps an already short cue untouched', () {
      final cue = _cue(0, 1000, 'こんにちは');
      expect(JapaneseStudyTimeline.splitCue(cue).single, same(cue));
    });
  });

  group('AI sentence boundaries', () {
    test('flags long cues without any sentence-ending punctuation', () {
      expect(
        JapaneseStudyTimeline.needsSegmentation(
          'バカだった野経よりいい並びだなこの目にあらがえない',
        ),
        isTrue,
      );
      expect(
        JapaneseStudyTimeline.needsSegmentation('バカだった。'),
        isFalse,
      );
      expect(JapaneseStudyTimeline.needsSegmentation('短い'), isFalse);
    });

    test('keeps the original text when applying model boundaries', () {
      const source = 'バカだった野経よりいい並びだなこの目にあらがえない';
      final cue = _cue(1000, 5000, source);
      final result = JapaneseStudyTimeline.splitCueBySegments(cue, [
        'バカだった',
        '野経よりいい並びだな',
        'この目にあらがえない',
      ]);
      expect(result, hasLength(3));
      expect(
        result.map((piece) => piece.text).toList(),
        ['バカだった', '野経よりいい並びだな', 'この目にあらがえない'],
      );
      expect(result.first.start, cue.start);
      expect(result.last.end, cue.end);
      for (var i = 1; i < result.length; i++) {
        expect(result[i].start, result[i - 1].end);
      }
    });

    test('rejects boundaries that would change the recognized text', () {
      final cue = _cue(1000, 5000, 'バカだった野経よりいい並びだな');
      final result = JapaneseStudyTimeline.splitCueBySegments(cue, [
        'バカだった',
        '夜景よりいい並びだな',
      ]);
      expect(result, hasLength(1));
      expect(result.single, same(cue));
    });

    test('expands cues by the cached sentence pieces', () {
      final cues = [
        _cue(0, 1000, '短い'),
        _cue(1000, 5000, 'バカだった野経よりいい並びだなこの目にあらがえない'),
      ];
      final expanded = JapaneseStudyTimeline.applySegments(cues, const {
        1: ['バカだった', '野経よりいい並びだな', 'この目にあらがえない'],
      });
      expect(expanded, hasLength(4));
      expect(expanded.first, same(cues.first));
      expect(
        expanded.skip(1).map((cue) => cue.text).toList(),
        ['バカだった', '野経よりいい並びだな', 'この目にあらがえない'],
      );
    });
  });

  group('token highlighting', () {
    final line = JapaneseStudyLine(
      start: Duration.zero,
      end: const Duration(seconds: 5),
      text: '今日は晴れです。',
      tokens: [
        _token('今日', 'きょう', '名詞'),
        _token('、', '', '記号'),
        _token('は', 'は', '助詞'),
        _token('晴れ', 'はれ', '名詞'),
        _token('です', 'です', '助動詞'),
        _token('。', '', '記号'),
      ],
    );

    test('starts on the first spoken token', () {
      expect(
        JapaneseStudyTimeline.tokenIndexAt(
          line: line,
          position: Duration.zero,
        ),
        0,
      );
    });

    test('advances with playback time', () {
      expect(
        JapaneseStudyTimeline.tokenIndexAt(
          line: line,
          position: const Duration(milliseconds: 1500),
        ),
        2,
      );
      expect(
        JapaneseStudyTimeline.tokenIndexAt(
          line: line,
          position: const Duration(milliseconds: 2200),
        ),
        3,
      );
    });

    test('never selects punctuation and holds the previous word', () {
      expect(
        JapaneseStudyTimeline.tokenIndexAt(
          line: line,
          position: const Duration(milliseconds: 4500),
        ),
        4,
      );
      expect(
        JapaneseStudyTimeline.tokenIndexAt(
          line: line,
          position: const Duration(seconds: 6),
        ),
        4,
      );
    });

    test('returns minus one before the line starts', () {
      expect(
        JapaneseStudyTimeline.tokenIndexAt(
          line: line,
          position: const Duration(milliseconds: -1),
        ),
        -1,
      );
    });
  });
}
