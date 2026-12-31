import 'dart:io';

import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/utils/filter_audit.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('xiaoplus-dyn-audit-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.localCache = await Hive.openBox('localCache');
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  tearDown(() {
    FilterAudit.onBatch = null;
    FilterAudit.clear();
  });

  test('keeps the embedded video target on a filtered dynamic', () async {
    FilterAudit.onBatch = () {};

    final data = DynamicsDataModel.fromJson({
      'has_more': false,
      'items': [
        {
          'id_str': '1',
          'type': 'DYNAMIC_TYPE_AV',
          'modules': {
            'module_dynamic': {
              'desc': {'text': '普通动态正文'},
              'major': {
                'type': 'MAJOR_TYPE_ARCHIVE',
                'archive': {
                  'aid': 123,
                  'bvid': 'BVDYNAMIC',
                  'cid': 456,
                  'title': '老日字幕05 老爸祭天',
                  'cover': 'https://example.invalid/dyn.jpg',
                },
              },
            },
          },
        },
      ],
    });

    expect(data.items, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 350));

    final item = FilterAudit.entries.value.single.item;
    expect(item.video?.bvid, 'BVDYNAMIC');
    expect(item.video?.aid, 123);
    expect(item.video?.title, '老日字幕05 老爸祭天');
    expect(item.hits.first.field, '视频标题');
  });
}
