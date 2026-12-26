import 'dart:io';

import 'package:PiliPlus/models/common/theme/theme_color_type.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:PiliPlus/utils/official_verify_filter.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('xiaoplus-defaults-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('search recommendations are off by default', () {
    expect(Pref.enableTrending, isFalse);
    expect(Pref.enableSearchRcmd, isFalse);
    expect(Pref.searchSuggestion, isFalse);
    expect(Pref.enableSearchWord, isFalse);
  });

  test('recommendation whitelist always includes built-in words', () {
    expect(RecommendFilter.allowList.allows('AI绘画'), isTrue);
    expect(RecommendFilter.allowList.allows('日腐动画'), isTrue);
    expect(RecommendFilter.allowList.allows('普通视频'), isFalse);
  });

  test('keyword filters keep the forced words when settings are empty', () {
    expect(RecommendFilter.rcmdRegExp.hasMatch('普通视频'), isFalse);
    expect(RecommendFilter.rcmdRegExp.hasMatch('有一些台字'), isTrue);
  });

  test('related video tag lookup is enabled by default', () {
    expect(Pref.enableRelatedTagFilter, isTrue);
  });

  test('blue-badge filtering only targets institution verification', () {
    expect(Pref.blockBlueVerifiedUp, isTrue);
    expect(OfficialVerifyFilter.isBlueType(1), isTrue);
    expect(OfficialVerifyFilter.isBlueType(0), isFalse);
    expect(OfficialVerifyFilter.isBlueType(-1), isFalse);
    expect(OfficialVerifyFilter.isBlueOfficial(1), isTrue);
    expect(OfficialVerifyFilter.isBlueOfficial(0), isFalse);
  });

  test('theme defaults are pure black, deep purple, without dynamic color', () {
    expect(Pref.isPureBlackTheme, isTrue);
    expect(Pref.dynamicColor, isFalse);
    expect(colorThemeTypes[Pref.customColor].label, '深紫色');
  });
}
