import 'dart:async';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/services/japanese/japanese_morph_analyzer.dart';
import 'package:PiliPlus/services/japanese/japanese_subtitle_service.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

/// Holds all state for the subtitle-based Japanese study mode.
class JapaneseStudyController extends GetxController {
  JapaneseStudyController(this._video);

  final VideoDetailController _video;

  final RxBool enabled = false.obs;
  final RxBool loading = false.obs;
  final RxnString error = RxnString();
  final RxnString status = RxnString();
  final Rxn<List<JapaneseStudyLine>> lines = Rxn<List<JapaneseStudyLine>>();
  final RxInt currentIndex = (-1).obs;
  final RxInt progress = 0.obs;
  final RxInt total = 0.obs;

  final Rxn<Subtitle> japaneseTrack = Rxn<Subtitle>();
  final Rxn<Subtitle> chineseTrack = Rxn<Subtitle>();

  final RxBool showFurigana = true.obs;
  final RxBool showRomaji = true.obs;
  final RxBool showPosColors = true.obs;
  final RxBool showTranslation = true.obs;

  Worker? _positionWorker;
  int _runId = 0;

  @override
  void onInit() {
    super.onInit();
    _positionWorker = ever<int>(
      _video.plPlayerController.position,
      _onPosition,
    );
  }

  Future<void> start() async {
    if (enabled.value) return;
    if (!JapaneseMorphAnalyzer.instance.isSupported) {
      SmartDialog.showToast('当前平台暂不支持日语学习模式');
      return;
    }
    final subtitles = _video.subtitles;
    Subtitle? jp;
    final selected = _video.vttSubtitlesIndex.value;
    if (selected > 0 && selected <= subtitles.length) {
      final current = subtitles[selected - 1];
      if (JapaneseSubtitleService.isJapaneseSubtitle(current)) {
        jp = current;
      }
    }
    jp ??= JapaneseSubtitleService.pickJapaneseSubtitle(subtitles);
    if (jp == null) {
      SmartDialog.showToast('未找到日语字幕，该视频暂不能使用日语学习模式');
      return;
    }

    japaneseTrack.value = jp;
    chineseTrack.value = JapaneseSubtitleService.pickChineseSubtitle(
      subtitles,
      exclude: jp,
    );
    enabled.value = true;
    await _load();
  }

  Future<void> retry() async {
    if (!enabled.value || loading.value) return;
    await _load();
  }

  Future<void> _load() async {
    final jp = japaneseTrack.value;
    if (jp == null) return;
    final runId = ++_runId;
    loading.value = true;
    error.value = null;
    lines.value = null;
    currentIndex.value = -1;
    progress.value = 0;
    total.value = 0;
    status.value = '正在加载日语字幕…';

    try {
      final sourceCues = await JapaneseSubtitleService.loadCues(jp);
      if (!_isCurrent(runId)) return;
      if (sourceCues.isEmpty) {
        throw const FormatException('日语字幕为空');
      }

      var translations = const <int, String>{};
      final zh = chineseTrack.value;
      if (zh != null) {
        status.value = '正在加载中文字幕…';
        try {
          final translationCues = await JapaneseSubtitleService.loadCues(zh);
          if (!_isCurrent(runId)) return;
          translations = JapaneseSubtitleService.alignTranslations(
            source: sourceCues,
            translation: translationCues,
          );
        } catch (_) {
          // A missing translation track must not prevent the source text from
          // being shown. The panel tells the user that translation is absent.
          translations = const {};
        }
      }
      if (!_isCurrent(runId)) return;

      status.value = '正在初始化日语词典（首次使用会慢一些）…';
      final analyzer = JapaneseMorphAnalyzer.instance;
      await analyzer.ensureInitialized();
      if (!_isCurrent(runId)) return;

      total.value = sourceCues.length;
      final result = <JapaneseStudyLine>[];
      for (var i = 0; i < sourceCues.length; i++) {
        if (!_isCurrent(runId)) return;
        final cue = sourceCues[i];
        final tokens = await analyzer.analyze(cue.text);
        if (!_isCurrent(runId)) return;
        result.add(
          JapaneseStudyLine(
            start: cue.start,
            end: cue.end,
            text: cue.text,
            tokens: tokens,
            translation: translations[i],
          ),
        );
        progress.value = i + 1;
        status.value = '正在分析 ${i + 1}/${sourceCues.length}…';
        if (i % 8 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      if (!_isCurrent(runId)) return;

      status.value = null;
      loading.value = false;
      lines.value = result;
      _onPosition(_video.plPlayerController.position.value);
    } catch (e) {
      if (!_isCurrent(runId)) return;
      loading.value = false;
      status.value = null;
      error.value = _describeError(e);
      lines.value = null;
    }
  }

  bool _isCurrent(int runId) => runId == _runId && !isClosed;

  void stop() {
    _runId++;
    enabled.value = false;
    loading.value = false;
    status.value = null;
    error.value = null;
    lines.value = null;
    currentIndex.value = -1;
    progress.value = 0;
    total.value = 0;
    japaneseTrack.value = null;
    chineseTrack.value = null;
  }

  void onVideoChanged() {
    stop();
  }

  void seekTo(int index) {
    final list = lines.value;
    if (list == null || index < 0 || index >= list.length) return;
    _video.plPlayerController.seekTo(list[index].start);
  }

  void _onPosition(int seconds) {
    final list = lines.value;
    if (list == null || list.isEmpty) {
      if (currentIndex.value != -1) currentIndex.value = -1;
      return;
    }
    final index = JapaneseSubtitleService.lineIndexAt(
      list,
      Duration(seconds: seconds),
    );
    if (index != currentIndex.value) currentIndex.value = index;
  }

  static String _describeError(Object error) {
    if (error is FormatException) return error.message;
    if (error is UnsupportedError) {
      return error.message ?? '当前平台暂不支持日语分析';
    }
    final text = error.toString();
    for (final prefix in const ['Exception: ', 'Bad state: ']) {
      if (text.startsWith(prefix)) return text.substring(prefix.length);
    }
    return text;
  }

  @override
  void onClose() {
    _runId++;
    _positionWorker?.dispose();
    _positionWorker = null;
    super.onClose();
  }
}
