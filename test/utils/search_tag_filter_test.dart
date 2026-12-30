import 'dart:io';

import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

Map<String, dynamic> _item({
  required int id,
  required String title,
  required String tag,
  String description = '',
}) => {
  'id': id,
  'aid': id,
  'bvid': 'BV$id',
  'title': title,
  'description': description,
  'pic': '',
  'pubdate': 1,
  'senddate': 1,
  'duration': '01:00',
  'mid': 1,
  'author': '正常UP',
  'upic': '',
  'play': 1,
  'danmaku': 1,
  'favorite': 0,
  'review': 0,
  'like': 0,
  'tag': tag,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('xiaoplus-search-tag-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localCache = await Hive.openBox('localCache');
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('search video results filter the search tag field', () {
    final data = SearchVideoData.fromJson({
      'numResults': 3,
      'result': [
        _item(id: 1, title: '普通标题一', tag: '正常,爆款'),
        _item(id: 2, title: '普通标题二', tag: '正常'),
        _item(id: 3, title: '普通标题三', tag: '正常', description: '简介里有中国'),
      ],
    });

    expect(Pref.banWordForSearch, isEmpty);
    expect(data.list!.map((e) => e.id), [2]);
    expect(
      data.filteredItems.map(
        (item) =>
            '${item.title}:${item.hits.map((hit) => '${hit.field}/${hit.word}').join(',')}',
      ),
      [
        '普通标题一:标签/爆',
        '普通标题三:简介/中国',
      ],
    );
    expect(
      data.filteredItems.map((item) => item.video?.bvid),
      ['BV1', 'BV3'],
    );
  });
}
