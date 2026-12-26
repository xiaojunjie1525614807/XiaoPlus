import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_subtitle_service.dart';
import 'package:flutter_test/flutter_test.dart';

Subtitle _subtitle({
  required int id,
  required String lan,
  String? lanDoc,
  bool isAi = false,
}) {
  return Subtitle(
    id: id,
    lan: lan,
    lanDoc: lanDoc,
    type: isAi ? 1 : 0,
    isAi: isAi,
  );
}

JapaneseSubtitleCue _cue(int startMs, int endMs, String text) {
  return JapaneseSubtitleCue(
    start: Duration(milliseconds: startMs),
    end: Duration(milliseconds: endMs),
    text: text,
  );
}

JapaneseStudyLine _line(int startMs, int endMs) {
  return JapaneseStudyLine(
    start: Duration(milliseconds: startMs),
    end: Duration(milliseconds: endMs),
    text: '',
    tokens: const [],
  );
}

void main() {
  group('subtitle language detection', () {
    test('detects Japanese tracks', () {
      expect(
        JapaneseSubtitleService.isJapaneseSubtitle(
          _subtitle(id: 1, lan: 'ja', lanDoc: '日本語'),
        ),
        isTrue,
      );
      expect(
        JapaneseSubtitleService.isJapaneseSubtitle(
          _subtitle(id: 1, lan: 'ai-ja', isAi: true),
        ),
        isTrue,
      );
      expect(
        JapaneseSubtitleService.isJapaneseSubtitle(
          _subtitle(id: 1, lan: 'zh-Hans', lanDoc: '简体中文'),
        ),
        isFalse,
      );
    });

    test('detects AI Chinese tracks', () {
      expect(
        JapaneseSubtitleService.isChineseSubtitle(
          _subtitle(id: 1, lan: 'ai-zh', isAi: true),
        ),
        isTrue,
      );
      expect(
        JapaneseSubtitleService.isChineseSubtitle(
          _subtitle(id: 1, lan: 'ja', lanDoc: '日本語'),
        ),
        isFalse,
      );
    });

    test('prefers human tracks over AI tracks', () {
      final ai = _subtitle(id: 1, lan: 'ai-ja', isAi: true);
      final human = _subtitle(id: 2, lan: 'ja');
      expect(
        identical(
          JapaneseSubtitleService.pickJapaneseSubtitle([ai, human]),
          human,
        ),
        isTrue,
      );
      expect(
        JapaneseSubtitleService.pickChineseSubtitle(
          [
            _subtitle(id: 3, lan: 'zh-Hans'),
            _subtitle(id: 4, lan: 'ai-zh', isAi: true),
          ],
          exclude: human,
        )?.id,
        3,
      );
    });
  });

  group('subtitle parsing', () {
    test('parses Bilibili JSON cues and sorts them', () {
      final bytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'body': [
              {'from': 3.5, 'to': 4.25, 'content': ' 二つ目 <b>です</b> '},
              {'from': 0, 'to': 1.2, 'content': '最初の\nセリフ'},
              {'from': 2, 'to': 2, 'content': '同時刻'},
              {'from': 5, 'to': 6, 'content': '  '},
            ],
          }),
        ),
      );
      final cues = JapaneseSubtitleService.parseCues(bytes);
      expect(cues.map((cue) => cue.text), ['最初の セリフ', '同時刻', '二つ目 です']);
      expect(cues.first.start, Duration.zero);
      expect(cues.first.end, const Duration(milliseconds: 1200));
      expect(cues[1].end, const Duration(milliseconds: 2200));
      expect(cues.last.end, const Duration(milliseconds: 4250));
    });

    test('rejects malformed subtitle JSON', () {
      expect(
        () => JapaneseSubtitleService.parseDecodedCues({'foo': 'bar'}),
        throwsFormatException,
      );
    });
  });

  group('translation alignment', () {
    test('joins overlapping translation cues', () {
      final result = JapaneseSubtitleService.alignTranslations(
        source: [_cue(0, 2000, '日本語')],
        translation: [_cue(0, 900, '中文'), _cue(1000, 2100, '译文')],
      );
      expect(result[0], '中文译文');
    });

    test('falls back to the nearest cue within one second', () {
      final result = JapaneseSubtitleService.alignTranslations(
        source: [_cue(1000, 2000, '日本語')],
        translation: [_cue(2400, 3000, '近い翻訳')],
      );
      expect(result[0], '近い翻訳');
    });

    test('does not attach far-away translations', () {
      final result = JapaneseSubtitleService.alignTranslations(
        source: [_cue(1000, 2000, '日本語')],
        translation: [_cue(5000, 6000, '遠い翻訳')],
      );
      expect(result, isEmpty);
    });

    test('returns an empty map without a translation track', () {
      expect(
        JapaneseSubtitleService.alignTranslations(
          source: [_cue(0, 1000, '日本語')],
        ),
        isEmpty,
      );
    });
  });

  group('current line lookup', () {
    test('returns the last started line', () {
      final lines = [_line(1000, 2000), _line(3000, 4000)];
      expect(
        JapaneseSubtitleService.lineIndexAt(lines, Duration.zero),
        -1,
      );
      expect(
        JapaneseSubtitleService.lineIndexAt(
          lines,
          const Duration(milliseconds: 1500),
        ),
        0,
      );
      expect(
        JapaneseSubtitleService.lineIndexAt(
          lines,
          const Duration(milliseconds: 2500),
        ),
        0,
      );
      expect(
        JapaneseSubtitleService.lineIndexAt(
          lines,
          const Duration(milliseconds: 3500),
        ),
        1,
      );
      expect(
        JapaneseSubtitleService.lineIndexAt(
          lines,
          const Duration(milliseconds: 9000),
        ),
        1,
      );
    });
  });
}
