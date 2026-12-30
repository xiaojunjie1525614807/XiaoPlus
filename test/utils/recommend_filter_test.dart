import 'dart:io';

import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/utils/filter_words.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Map<String, dynamic> _videoJson({
  required String title,
  String owner = '普通UP',
}) => {
  'id': 1,
  'bvid': 'BV1',
  'cid': 1,
  'goto': 'av',
  'uri': '',
  'pic': '',
  'title': title,
  'duration': 100,
  'pubdate': 1,
  'owner': {'mid': 1, 'name': owner, 'face': ''},
  'stat': {'view': 100000, 'like': 10000, 'danmaku': 0},
  'is_followed': 0,
};

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('xiaoplus-recommend-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('collects matched forced words and fields in recommendations', () {
    final video = RcmdVideoItemModel.fromJson(
      _videoJson(title: '关于台湾和台海的视频'),
    )..tagNames = ['日语'];

    final hits = RecommendFilter.keywordHits(video);

    expect(
      hits.map((hit) => '${hit.field}/${hit.word}').toList(),
      ['标题/台湾', '标题/台海'],
    );
  });

  test('passes a filtered video and its hits to the callback', () {
    final recorded = <FilteredItemDetail>[];
    final video = RcmdVideoItemModel.fromJson(_videoJson(title: '谈到台海'));

    final removed = RecommendFilter.filterWithExempt(
      video,
      onKeywordFiltered: recorded.add,
    );

    expect(removed, isTrue);
    expect(recorded, hasLength(1));
    expect(recorded.single.title, '谈到台海');
    expect(recorded.single.hits.single.word, '台海');
    expect(recorded.single.video?.bvid, 'BV1');
    expect(recorded.single.video?.cid, 1);
  });
}
