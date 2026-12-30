import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models/model_avatar.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/models/search/search_esports.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/em.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/filter_video_ref.dart';
import 'package:PiliPlus/utils/filter_words.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/parse_int.dart';
import 'package:PiliPlus/utils/search_filter.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

abstract class SearchNumData<T> {
  SearchNumData({
    this.numResults,
    this.list,
  });

  int? numResults;
  List<T>? list;
  final List<FilteredItemDetail> filteredItems = [];
}

class SearchVideoData extends SearchNumData<SearchVideoItemModel> {
  SearchVideoData({
    super.numResults,
    super.list,
  });

  SearchVideoData.fromJson(Map<String, dynamic> json, {String? keyword}) {
    numResults = (json['numResults'] as num?)?.toInt();
    if (json['result'] case List response) {
      list = _filterVideos(response, keyword: keyword);
    }
  }

  List<SearchVideoItemModel> _filterVideos(
    List<dynamic> raw, {
    String? keyword,
  }) {
    final result = <SearchVideoItemModel>[];
    for (final rawItem in raw) {
      if (rawItem is! Map<String, dynamic>) continue;
      if (GlobalData().blackMids.contains(rawItem['mid'])) continue;
      final item = SearchVideoItemModel.fromJson(rawItem);
      final blocked = SearchFilter.isBlockedAny([
        item.title,
        item.tag,
        item.desc,
        item.owner.name,
      ]);
      if (blocked) {
        final hits = SearchFilter.keywordHits([
          (field: '标题', text: item.title),
          (field: '标签', text: item.tag),
          (field: '简介', text: item.desc),
          (field: 'UP 主', text: item.owner.name),
        ]);
        if (hits.isNotEmpty) {
          filteredItems.add(
            FilteredItemDetail(
              title: item.title,
              hits: hits,
              video: filteredVideoRefFromModel(item),
            ),
          );
        }
        continue;
      }
      if (!SearchFilter.allowByQuery(keyword, [item.title])) continue;
      result.add(item);
    }
    return result;
  }

  List<SearchUser>? searchUser;
  List<SearchPgcItemModel>? searchMedia;
  List<SearchActivity>? searchActivity;
  SearchEsports? searchEsports;

  SearchVideoData.fromSearchAll(
    Map<String, dynamic> json, {
    String? keyword,
  }) {
    numResults = (json['numResults'] as num?)?.toInt();
    if (json['result'] case List result when result.isNotEmpty) {
      for (final item in result) {
        switch (item['result_type']) {
          case 'video':
            if (item['data'] case List videos) {
              list = _filterVideos(videos, keyword: keyword);
            }
          case 'bili_user':
            if (item['data'] case List users when users.isNotEmpty) {
              for (final e in users) {
                if (!GlobalData().blackMids.contains(e['mid'])) {
                  final hits = SearchFilter.keywordHits([
                    (field: '用户名', text: e['uname'] as String?),
                    (field: '签名', text: e['usign'] as String?),
                    (field: '认证信息', text: e['verify_info'] as String?),
                  ]);
                  if (hits.isNotEmpty) {
                    filteredItems.add(
                      FilteredItemDetail(
                        title: e['uname'] as String? ?? '',
                        hits: hits,
                      ),
                    );
                  } else {
                    final user = SearchUser.fromJson(
                      e,
                      keyword: keyword,
                      filteredItems: filteredItems,
                    );
                    if (SearchFilter.allowByQuery(keyword, [user.uname])) {
                      (searchUser ??= <SearchUser>[]).add(user);
                    }
                  }
                }
              }
            }
          case 'media_bangumi' || 'media_ft':
            if (item['data'] case List medias when medias.isNotEmpty) {
              for (final media in medias) {
                final e = SearchPgcItemModel.fromJson(media);
                final title = e.title.map((t) => t.text).join();
                final hits = SearchFilter.keywordHits([
                  (field: '标题', text: title),
                  (field: '原名', text: e.orgTitle),
                ]);
                if (hits.isNotEmpty) {
                  filteredItems.add(
                    FilteredItemDetail(title: title, hits: hits),
                  );
                } else if (SearchFilter.allowByQuery(keyword, [
                  title,
                  e.orgTitle,
                ])) {
                  (searchMedia ??= <SearchPgcItemModel>[]).add(e);
                }
              }
            }
          case 'activity':
            if (item['data'] case List activities when activities.isNotEmpty) {
              for (final e in activities) {
                if (e['url'] case final String url
                    when url.startsWith(HttpString.liveUrl)) {
                  final model = SearchActivity.fromJson(e, url);
                  final hits = SearchFilter.keywordHits([
                    (field: '标题', text: model.title),
                    (field: '作者', text: model.author),
                    (field: '简介', text: model.desc),
                  ]);
                  if (hits.isNotEmpty) {
                    filteredItems.add(
                      FilteredItemDetail(
                        title: model.title ?? '',
                        hits: hits,
                      ),
                    );
                  } else if (SearchFilter.allowByQuery(keyword, [
                    model.title,
                  ])) {
                    (searchActivity ??= <SearchActivity>[]).add(model);
                  }
                }
              }
            }
          case 'esports':
            if (item['data'] case List esports when esports.isNotEmpty) {
              try {
                searchEsports = SearchEsports.fromJson(esports.first);
              } catch (_) {
                if (kDebugMode) rethrow;
              }
            }
        }
      }
    }
  }
}

class SearchActivity {
  int? id;
  String? title;
  String? desc;
  String? cover;
  String url;
  int? state;
  int? status;
  String? author;

  SearchActivity({
    this.id,
    this.title,
    this.desc,
    this.cover,
    required this.url,
    this.state,
    this.status,
    this.author,
  });

  factory SearchActivity.fromJson(Map<String, dynamic> json, String url) {
    return SearchActivity(
      id: json['id'] as int?,
      title: json['title'] as String?,
      desc: json['desc'] as String?,
      cover: json['cover'] as String?,
      url: url,
      state: json['state'] as int?,
      status: json['status'] as int?,
      author: json['author'] as String?,
    );
  }
}

class SearchUser {
  int? mid;
  String? uname;
  String? usign;
  int? fans;
  int? videos;
  String? upic;
  String? verifyInfo;
  int? level;
  int? gender;
  int? isUpuser;
  int? isLive;
  int? roomId;
  List<SearchVideoItemModel>? res;
  BaseOfficialVerify? officialVerify;
  int? isSeniorMember;

  SearchUser({
    this.mid,
    this.uname,
    this.usign,
    this.fans,
    this.videos,
    this.upic,
    this.verifyInfo,
    this.level,
    this.gender,
    this.isUpuser,
    this.isLive,
    this.roomId,
    this.res,
    this.officialVerify,
    this.isSeniorMember,
  });

  factory SearchUser.fromJson(
    Map<String, dynamic> json, {
    String? keyword,
    List<FilteredItemDetail>? filteredItems,
  }) {
    List<SearchVideoItemModel>? res;
    if (json['res'] case List rawRes) {
      res = <SearchVideoItemModel>[];
      for (final raw in rawRes) {
        final item = SearchVideoItemModel.fromJson(
          raw as Map<String, dynamic>,
        );
        final blocked = SearchFilter.isBlockedAny([
          item.title,
          item.tag,
          item.desc,
          item.owner.name,
        ]);
        if (blocked) {
          final hits = SearchFilter.keywordHits([
            (field: '标题', text: item.title),
            (field: '标签', text: item.tag),
            (field: '简介', text: item.desc),
            (field: 'UP 主', text: item.owner.name),
          ]);
          if (hits.isNotEmpty) {
            filteredItems?.add(
              FilteredItemDetail(
                title: item.title,
                hits: hits,
                video: filteredVideoRefFromModel(item),
              ),
            );
          }
          continue;
        }
        if (SearchFilter.allowByQuery(keyword, [item.title])) {
          res.add(item);
        }
      }
    }
    return SearchUser(
      mid: json['mid'] as int?,
      uname: json['uname'] as String?,
      usign: json['usign'] as String?,
      fans: json['fans'] as int?,
      videos: json['videos'] as int?,
      upic: json['upic'] as String?,
      verifyInfo: json['verify_info'] as String?,
      level: json['level'] as int?,
      gender: json['gender'] as int?,
      isUpuser: json['is_upuser'] as int?,
      isLive: json['is_live'] as int?,
      roomId: json['room_id'] as int?,
      res: res,
      officialVerify: json['official_verify'] == null
          ? null
          : BaseOfficialVerify.fromJson(
              json['official_verify'] as Map<String, dynamic>,
            ),
      isSeniorMember: json['is_senior_member'] as int?,
    );
  }
}

class SearchVideoItemModel extends HorizontalVideoModel {
  int? id;
  String? arcurl;
  String? tag;
  int? ctime;

  @override
  int? get seasonId => aid;

  SearchVideoItemModel.fromJson(Map<String, dynamic> json) {
    id = json['id'];
    arcurl = json['arcurl'];
    aid = json['aid'];
    bvid = json['bvid'];
    tag = json['tag'];
    titleList = Em.regTitle(json['title']);
    title = titleList!.map((i) => i.text).join();
    desc = json['description'];
    cover = json['pic'];
    pubdate = json['pubdate'];
    ctime = json['senddate'];
    duration = DurationUtils.parseDuration(json['duration']);
    owner = SearchOwner.fromJson(json);
    stat = SearchStat.fromJson(json);
    switch (json['type']) {
      case 'ketang':
        badge = '课堂';
        isPugv = true;
      case 'live_room':
        badge = '直播';
        isLive = true;
        roomId = json['roomid'];
      default:
        if (json['is_union_video'] == 1) {
          badge = '合作';
        }
    }
  }
}

class SearchStat extends BaseStat {
  // 收藏数
  int? favorite;
  // 评论数
  int? reply;

  SearchStat.fromJson(Map<String, dynamic> json) {
    view = safeToInt(json['play']);
    danmu = safeToInt(json['danmaku']);
    favorite = safeToInt(json['favorite']);
    reply = safeToInt(json['review']);
    like = safeToInt(json['like']);
  }
}

class SearchOwner extends Owner {
  SearchOwner.fromJson(Map<String, dynamic> json) {
    mid = json["mid"];
    name = json["author"];
    face = json['upic'];
  }
}

class SearchUserData extends SearchNumData<SearchUserItemModel> {
  SearchUserData({
    super.numResults,
    super.list,
  });

  SearchUserData.fromJson(Map<String, dynamic> json, {String? keyword}) {
    numResults = (json['numResults'] as num?)?.toInt();
    if (json['result'] case List result) {
      final users = <SearchUserItemModel>[];
      for (final raw in result) {
        if (raw is! Map<String, dynamic>) continue;
        if (GlobalData().blackMids.contains(raw['mid'])) continue;
        final user = SearchUserItemModel.fromJson(raw);
        final hits = SearchFilter.keywordHits([
          (field: '用户名', text: user.uname),
          (field: '签名', text: user.usign),
          (field: '认证信息', text: user.verifyInfo),
        ]);
        if (hits.isNotEmpty) {
          filteredItems.add(
            FilteredItemDetail(title: user.uname ?? '', hits: hits),
          );
        } else if (SearchFilter.allowByQuery(keyword, [user.uname])) {
          users.add(user);
        }
      }
      list = users;
    }
  }
}

class SearchUserItemModel {
  SearchUserItemModel({
    this.type,
    this.mid,
    this.uname,
    this.usign,
    this.fans,
    this.videos,
    this.upic,
    this.faceNft,
    this.faceNftType,
    this.verifyInfo,
    this.level,
    this.gender,
    this.isUpUser,
    this.isLive,
    this.roomId,
    this.officialVerify,
    this.isSeniorMember,
  });

  String? type;
  int? mid;
  String? uname;
  String? usign;
  int? fans;
  int? videos;
  String? upic;
  int? faceNft;
  int? faceNftType;
  String? verifyInfo;
  int? level;
  int? gender;
  int? isUpUser;
  int? isLive;
  int? roomId;
  BaseOfficialVerify? officialVerify;
  int? isSeniorMember;

  SearchUserItemModel.fromJson(Map<String, dynamic> json) {
    type = json['type'];
    mid = json['mid'];
    uname = json['uname'];
    usign = json['usign'];
    fans = json['fans'];
    videos = json['videos'];
    upic = json['upic'];
    faceNft = json['face_nft'];
    faceNftType = json['face_nft_type'];
    verifyInfo = json['verify_info'];
    level = json['level'];
    gender = json['gender'];
    isUpUser = json['is_upuser'];
    isLive = json['is_live'];
    roomId = json['room_id'];
    officialVerify = json['official_verify'] == null
        ? null
        : BaseOfficialVerify.fromJson(json['official_verify']);
    isSeniorMember = json['is_senior_member'];
  }
}

class SearchLiveData extends SearchNumData<SearchLiveItemModel> {
  SearchLiveData({
    super.numResults,
    super.list,
  });

  SearchLiveData.fromJson(Map<String, dynamic> json, {String? keyword}) {
    numResults = (json['numResults'] as num?)?.toInt();
    if (json['result'] case List result) {
      final rooms = <SearchLiveItemModel>[];
      for (final raw in result) {
        if (raw is! Map<String, dynamic>) continue;
        if (GlobalData().blackMids.contains(raw['uid'])) continue;
        final room = SearchLiveItemModel.fromJson(raw);
        final title = room.title.map((t) => t.text).join();
        final hits = SearchFilter.keywordHits([
          (field: '标题', text: title),
          (field: 'UP 主', text: room.uname),
          (field: '标签', text: room.tags),
        ]);
        if (hits.isNotEmpty) {
          filteredItems.add(
            FilteredItemDetail(title: title, hits: hits),
          );
        } else if (SearchFilter.allowByQuery(keyword, [title])) {
          rooms.add(room);
        }
      }
      list = rooms;
    }
  }
}

class SearchLiveItemModel {
  SearchLiveItemModel({
    this.rankOffset,
    this.uid,
    this.tags,
    this.liveTime,
    this.uname,
    this.uface,
    this.face,
    this.userCover,
    this.type,
    required this.title,
    this.cover,
    this.pic,
    this.online,
    this.rankIndex,
    this.rankScore,
    this.roomid,
    this.attentions,
    this.cateName,
  });

  int? rankOffset;
  int? uid;
  String? tags;
  String? liveTime;
  String? uname;
  String? uface;
  String? face;
  String? userCover;
  String? type;
  late List<({bool isEm, String text})> title;
  String? cover;
  String? pic;
  int? online;
  int? rankIndex;
  int? rankScore;
  int? roomid;
  int? attentions;
  String? cateName;
  Map? watchedShow;

  SearchLiveItemModel.fromJson(Map<String, dynamic> json) {
    rankOffset = json['rank_offset'];
    uid = json['uid'];
    tags = json['tags'];
    liveTime = json['live_time'];
    uname = json['uname'];
    uface = json['uface'];
    face = json['uface'];
    userCover = json['user_cover'];
    type = json['type'];
    title = Em.regTitle(json['title']);
    cover = json['cover'];
    pic = json['cover'];
    online = json['online'];
    rankIndex = json['rank_index'];
    rankScore = json['rank_score'];
    roomid = json['roomid'];
    attentions = json['attentions'];
    cateName = Em.regCate(json['cate_name']);
  }
}

class SearchPgcData extends SearchNumData<SearchPgcItemModel> {
  SearchPgcData({
    super.numResults,
    super.list,
  });

  SearchPgcData.fromJson(Map<String, dynamic> json, {String? keyword}) {
    numResults = (json['numResults'] as num?)?.toInt();
    if (json['result'] case List result) {
      final medias = <SearchPgcItemModel>[];
      for (final raw in result) {
        if (raw is! Map<String, dynamic>) continue;
        final media = SearchPgcItemModel.fromJson(raw);
        final title = media.title.map((t) => t.text).join();
        final hits = SearchFilter.keywordHits([
          (field: '标题', text: title),
          (field: '原名', text: media.orgTitle),
        ]);
        if (hits.isNotEmpty) {
          filteredItems.add(
            FilteredItemDetail(title: title, hits: hits),
          );
        } else if (SearchFilter.allowByQuery(keyword, [
          title,
          media.orgTitle,
        ])) {
          medias.add(media);
        }
      }
      list = medias;
    }
  }
}

class SearchPgcItemModel {
  SearchPgcItemModel({
    this.type,
    this.mediaId,
    required this.title,
    this.orgTitle,
    this.mediaType,
    this.cv,
    this.staff,
    this.seasonId,
    this.isAvid,
    this.hitEpids,
    this.seasonType,
    this.seasonTypeName,
    this.url,
    this.buttonText,
    this.isFollow,
    this.isSelection,
    this.cover,
    this.areas,
    this.styles,
    this.gotoUrl,
    this.desc,
    this.pubtime,
    this.mediaMode,
    this.mediaScore,
    this.indexShow,
  });

  String? type;
  int? mediaId;
  late List<({bool isEm, String text})> title;
  String? orgTitle;
  int? mediaType;
  String? cv;
  String? staff;
  int? seasonId;
  bool? isAvid;
  String? hitEpids;
  int? seasonType;
  String? seasonTypeName;
  String? url;
  String? buttonText;
  int? isFollow;
  int? isSelection;
  String? cover;
  String? areas;
  String? styles;
  String? gotoUrl;
  String? desc;
  int? pubtime;
  int? mediaMode;
  Map? mediaScore;
  String? indexShow;

  SearchPgcItemModel.fromJson(Map<String, dynamic> json) {
    type = json['type'];
    mediaId = json['media_id'];
    title = Em.regTitle(json['title']);
    orgTitle = json['org_title'];
    mediaType = json['media_type'];
    cv = json['cv'];
    staff = json['staff'];
    seasonId = json['season_id'];
    isAvid = json['is_avid'];
    hitEpids = json['hit_epids'];
    seasonType = json['season_type'];
    seasonTypeName = json['season_type_name'];
    url = json['url'];
    buttonText = json['button_text'];
    isFollow = json['is_follow'];
    isSelection = json['is_selection'];
    cover = json['cover'];
    areas = json['areas'];
    styles = json['styles'];
    gotoUrl = json['goto_url'];
    desc = json['desc'];
    pubtime = json['pubtime'];
    mediaMode = json['media_mode'];
    mediaScore = json['media_score'];
    indexShow = json['index_show'];
  }
}

class SearchArticleData extends SearchNumData<SearchArticleItemModel> {
  SearchArticleData({
    super.numResults,
    super.list,
  });

  SearchArticleData.fromJson(Map<String, dynamic> json, {String? keyword}) {
    numResults = (json['numResults'] as num?)?.toInt();
    if (json['result'] case List result) {
      final articles = <SearchArticleItemModel>[];
      for (final raw in result) {
        if (raw is! Map<String, dynamic>) continue;
        if (GlobalData().blackMids.contains(raw['mid'])) continue;
        final article = SearchArticleItemModel.fromJson(raw);
        final hits = SearchFilter.keywordHits([
          (field: '标题', text: article.subTitle),
          (field: '简介', text: article.desc),
        ]);
        if (hits.isNotEmpty) {
          filteredItems.add(
            FilteredItemDetail(
              title: article.subTitle ?? '',
              hits: hits,
            ),
          );
        } else if (SearchFilter.allowByQuery(keyword, [article.subTitle])) {
          articles.add(article);
        }
      }
      list = articles;
    }
  }
}

class SearchArticleItemModel {
  SearchArticleItemModel({
    this.pubTime,
    this.like,
    required this.title,
    this.subTitle,
    this.rankOffset,
    this.mid,
    this.imageUrls,
    this.id,
    this.categoryId,
    this.view,
    this.reply,
    this.desc,
    this.rankScore,
    this.type,
    this.templateId,
    this.categoryName,
  });

  int? pubTime;
  int? like;
  late List<({bool isEm, String text})> title;
  String? subTitle;
  int? rankOffset;
  int? mid;
  List<String>? imageUrls;
  int? id;
  int? categoryId;
  int? view;
  int? reply;
  String? desc;
  int? rankScore;
  String? type;
  int? templateId;
  String? categoryName;

  SearchArticleItemModel.fromJson(Map<String, dynamic> json) {
    pubTime = json['pub_time'];
    like = json['like'];
    title = Em.regTitle(json['title']);
    subTitle = title.map((e) => e.text).join();
    rankOffset = json['rank_offset'];
    mid = json['mid'];
    imageUrls = (json['image_urls'] as List?)?.fromCast();
    id = json['id'];
    categoryId = json['category_id'];
    view = json['view'];
    reply = json['reply'];
    desc = json['desc'];
    rankScore = json['rank_score'];
    type = json['type'];
    templateId = json['templateId'];
    categoryName = json['category_name'];
  }
}
