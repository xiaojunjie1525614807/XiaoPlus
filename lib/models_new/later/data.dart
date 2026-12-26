import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/utils/filter_words.dart';

class LaterData {
  int? count;
  List<LaterItemModel>? list;

  LaterData({this.count, this.list});

  factory LaterData.fromJson(Map<String, dynamic> json) => LaterData(
    count: json['count'] as int?,
    list: (json['list'] as List<dynamic>?)
        ?.map((e) => LaterItemModel.fromJson(e as Map<String, dynamic>))
        .where(
          (e) => !FilterWords.matchesBuiltInAny([
            e.title,
            e.subtitle,
            e.owner?.name,
          ]),
        )
        .toList(),
  );
}
