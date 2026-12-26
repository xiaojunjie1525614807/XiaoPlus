import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/services/download/download_mp4.dart';
import 'package:flutter_test/flutter_test.dart';

BiliDownloadEntryInfo _entry({
  String title = '',
  String bvid = 'BV1test',
  PageInfo? pageData,
  EpInfo? ep,
  bool directDownload = false,
}) {
  return BiliDownloadEntryInfo(
    isCompleted: false,
    totalBytes: 0,
    downloadedBytes: 0,
    title: title,
    cover: '',
    preferedVideoQuality: 80,
    guessedTotalBytes: 0,
    totalTimeMilli: 0,
    danmakuCount: 0,
    avid: 1,
    bvid: bvid,
    pageData: pageData,
    ep: ep,
    directDownload: directDownload,
  );
}

PageInfo _page({String? part}) => PageInfo(
  cid: 1,
  page: 1,
  part: part,
  hasAlias: false,
  tid: 0,
);

EpInfo _episode(String title) => EpInfo(
  avId: 1,
  page: 0,
  danmaku: 1,
  cover: '',
  episodeId: 1,
  index: '1',
  indexTitle: title,
  showTitle: title,
  from: 'bangumi',
  seasonType: 1,
  width: 0,
  height: 0,
  rotate: 0,
);

void main() {
  group('DownloadMp4.fileName', () {
    test('uses the video title and part name', () {
      final entry = _entry(
        title: '视频标题',
        pageData: _page(part: 'P2'),
      );

      expect(DownloadMp4.fileName(entry), '视频标题 - P2.mp4');
    });

    test('uses the season title and episode title for bangumi', () {
      final entry = _entry(
        title: '番剧标题',
        ep: _episode('第1话'),
      );

      expect(DownloadMp4.fileName(entry), '番剧标题 - 第1话.mp4');
    });

    test('removes path separators and trailing dots', () {
      final entry = _entry(
        title: 'A/B:C*D?E.',
        pageData: _page(),
      );

      expect(DownloadMp4.fileName(entry), 'A_B_C_D_E.mp4');
    });

    test('falls back to bvid when the title is empty', () {
      final entry = _entry(bvid: 'BV1fallback');

      expect(DownloadMp4.fileName(entry), 'BV1fallback.mp4');
    });

    test('truncates very long names', () {
      final entry = _entry(
        title: '长' * 120,
        pageData: _page(),
      );

      final name = DownloadMp4.fileName(entry);
      expect(name.runes.length, 104);
      expect(name.endsWith('.mp4'), isTrue);
    });
  });

  group('DownloadMp4.mergeArguments', () {
    test('keeps video and audio streams without re-encoding', () {
      final args = DownloadMp4.mergeArguments(
        videoPath: '/tmp/video.m4s',
        audioPath: '/tmp/audio.m4s',
        outputPath: '/tmp/out.mp4',
      );

      expect(args, containsAllInOrder(['-i', '/tmp/video.m4s']));
      expect(args, containsAllInOrder(['-i', '/tmp/audio.m4s']));
      expect(args, containsAllInOrder(['-map', '0:v:0']));
      expect(args, containsAllInOrder(['-map', '1:a:0?']));
      expect(args, containsAllInOrder(['-c', 'copy']));
      expect(args.last, '/tmp/out.mp4');
    });

    test('omits audio input when a video has no audio track', () {
      final args = DownloadMp4.mergeArguments(
        videoPath: '/tmp/video.m4s',
        outputPath: '/tmp/out.mp4',
      );

      expect(args, isNot(contains('/tmp/audio.m4s')));
      expect(args, contains('0:v:0'));
      expect(args, isNot(contains('1:a:0?')));
    });
  });

  test('directDownload flag survives cache metadata serialization', () {
    final entry = _entry(
      title: 'video',
      pageData: _page(part: 'P1'),
      directDownload: true,
    );

    final restored = BiliDownloadEntryInfo.fromJson(entry.toJson(), '/tmp');

    expect(restored.directDownload, isTrue);
  });
}
