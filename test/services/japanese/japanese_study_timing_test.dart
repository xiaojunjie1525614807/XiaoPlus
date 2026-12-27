import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timing.dart';
import 'package:flutter_test/flutter_test.dart';

JapaneseSubtitleCue _cue(
  int startMs,
  int endMs,
  String text, {
  List<JapaneseTimingMark>? timing,
}) {
  return JapaneseSubtitleCue(
    start: Duration(milliseconds: startMs),
    end: Duration(milliseconds: endMs),
    text: text,
    timing: timing,
  );
}

JapaneseToken _token(String surface) {
  return JapaneseToken(
    surface: surface,
    reading: '',
    romaji: '',
    partOfSpeech: '名詞',
    partOfSpeechDetail: '',
    baseForm: surface,
    pronunciation: '',
  );
}

void main() {
  test('builds character timing marks from local ASR tokens', () {
    final marks = JapaneseStudyTiming.marksFromTokens(
      text: '今日は晴れです。',
      tokens: const [' ', '今日', 'は', '晴れ', 'です', '。'],
      timestamps: const [1.0, 1.1, 1.2, 1.3, 1.4, 1.5],
      base: const Duration(seconds: 10),
    );
    expect(marks, isNotNull);
    expect(marks!.map((mark) => mark.offset).toList(), [0, 2, 3, 5, 7]);
    expect(
      marks.map((mark) => mark.time.inMilliseconds).toList(),
      [11100, 11200, 11300, 11400, 11500],
    );
  });

  test('rejects tokens that do not reconstruct the recognized text', () {
    expect(
      JapaneseStudyTiming.marksFromTokens(
        text: '今日は晴れです。',
        tokens: const ['今日', 'は', '雨', 'です', '。'],
        timestamps: const [1.0, 1.1, 1.2, 1.3, 1.4],
      ),
      isNull,
    );
  });

  test('maps original ASR timing onto grouped and re-punctuated text', () {
    const sourceText = '今日は晴れです。明日は雨です。';
    final sourceMarks = JapaneseStudyTiming.marksFromTokens(
      text: sourceText,
      tokens: const ['今日', 'は', '晴れ', 'です', '。', '明日', 'は', '雨', 'です', '。'],
      timestamps: const [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    );
    const finalText = '今日は晴れです、明日は雨です。';
    final aligned = JapaneseStudyTiming.alignCharacters(
      timedSources: [_cue(0, 10000, sourceText, timing: sourceMarks)],
      finalCues: [_cue(0, 10000, finalText)],
    );
    expect(aligned, isNotNull);
    final times = aligned!.single;
    expect(times.length, finalText.length);
    expect(times[7], isNull); // the comma
    expect(times[8], const Duration(seconds: 5));
    expect(times[9], const Duration(seconds: 5));
    expect(times[14], isNull); // the final period
  });

  test('derives MeCab token start times from character timings', () {
    const text = '今日は晴れです。';
    final tokens = [
      _token('今日'),
      _token('は'),
      _token('晴れ'),
      _token('です'),
      _token('。'),
    ];
    final characterTimes = <Duration?>[
      Duration.zero,
      Duration.zero,
      const Duration(milliseconds: 500),
      const Duration(seconds: 2),
      const Duration(seconds: 2),
      const Duration(seconds: 3),
      const Duration(seconds: 3),
      null,
    ];
    expect(
      JapaneseStudyTiming.tokenStarts(
        text: text,
        tokens: tokens,
        characterTimes: characterTimes,
      ),
      [
        Duration.zero,
        const Duration(milliseconds: 500),
        const Duration(seconds: 2),
        const Duration(seconds: 3),
        null,
      ],
    );
  });
}
