import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_detail/section.dart';
import 'package:PiliPlus/models_new/video/video_detail/ugc_season.dart';
import 'package:PiliPlus/models_new/video/video_tag/data.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('does not filter a video because of a part or season section title', () {
    final data = VideoDetailData()
      ..title = '日本地理（日语中字）'
      ..desc = '日本地理教学视频'
      ..owner = Owner(name: 'xin5xin')
      ..pages = [
        Part(page: 1, part: '中国四国地方 自然地形农业'),
      ]
      ..ugcSeason = UgcSeason(
        title: '日本地理',
        sections: [
          SectionItem(title: '中日两国语文对比'),
        ],
      );

    expect(
      UgcIntroController.shouldBlockVideoDetail(
        data: data,
        tags: const [],
      ),
      isFalse,
    );
  });

  test('still filters a video by its main metadata and tags', () {
    final data = VideoDetailData()
      ..title = '普通标题'
      ..desc = '普通简介'
      ..owner = Owner(name: '普通UP');

    expect(
      UgcIntroController.shouldBlockVideoDetail(data: data, tags: const []),
      isFalse,
    );

    data.title = '中国四国地方';
    final titleHits = UgcIntroController.keywordFilterHits(
      data: data,
      tags: const [],
    );
    expect(titleHits.single.field, '标题');
    expect(titleHits.single.word, '中国');
    expect(
      UgcIntroController.shouldBlockVideoDetail(data: data, tags: const []),
      isTrue,
    );

    data.title = '普通标题';
    expect(
      UgcIntroController.shouldBlockVideoDetail(
        data: data,
        tags: [VideoTagItem(tagName: '老')],
      ),
      isTrue,
    );
  });

  test('reports the field where each forced word matched', () {
    final data = VideoDetailData()
      ..title = '普通标题'
      ..desc = '简介提到中国四国地方'
      ..owner = Owner(name: '日语老师')
      ..ugcSeason = UgcSeason(title: '中日系列');

    final hits = UgcIntroController.keywordFilterHits(
      data: data,
      tags: [
        VideoTagItem(tagName: '华语'),
        VideoTagItem(tagName: '日语'),
      ],
    );
    final byField = {for (final hit in hits) hit.field: hit.word};

    expect(byField['简介'], '中国');
    expect(byField['UP 主'], '老');
    expect(byField['系列标题'], '中日');
    expect(byField['标签'], '华');
    expect(byField.containsKey('标题'), isFalse);
  });
}
