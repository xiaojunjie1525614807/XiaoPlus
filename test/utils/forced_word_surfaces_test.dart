import 'package:PiliPlus/models/search/suggest.dart';
import 'package:PiliPlus/models_new/fav/fav_detail/data.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/later/data.dart';
import 'package:PiliPlus/models_new/search/search_trending/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('removes forced words from search suggestions', () {
    final data = SearchSuggestModel.fromJson({
      'tag': [
        {'term': '正常', 'name': '正常'},
        {'term': '有爆点', 'name': '有爆点'},
        {'term': '汉J', 'name': '汉J'},
      ],
    });

    expect(data.tag!.map((e) => e.term), ['正常']);
  });

  test('removes forced words from search trending keywords', () {
    final data = SearchTrendingData.fromJson({
      'list': [
        {'keyword': '正常', 'show_name': '正常'},
        {'keyword': '翻车', 'show_name': '翻车'},
      ],
    });

    expect(data.list!.map((e) => e.keyword), ['正常']);
  });

  test('removes forced words from history, favorites and watch later', () {
    final history = HistoryData.fromJson({
      'list': [
        {'title': '正常视频'},
        {'title': '爆点视频'},
      ],
    });
    final later = LaterData.fromJson({
      'list': [
        {'title': '正常视频'},
        {'title': '歧视发言'},
      ],
    });
    final fav = FavDetailData.fromJson({
      'medias': [
        {'title': '正常视频'},
        {'title': '言论视频'},
      ],
    });

    expect(history.list!.map((e) => e.title), ['正常视频']);
    expect(later.list!.map((e) => e.title), ['正常视频']);
    expect(fav.medias!.map((e) => e.title), ['正常视频']);
  });
}
