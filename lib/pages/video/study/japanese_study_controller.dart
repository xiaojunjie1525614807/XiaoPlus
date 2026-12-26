import 'dart:async';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/setting/pages/japanese_asr_setting.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_service.dart';
import 'package:PiliPlus/services/japanese/japanese_morph_analyzer.dart';
import 'package:PiliPlus/services/japanese/japanese_subtitle_service.dart';
import 'package:PiliPlus/services/japanese/qwen_asr_client.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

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

  /// Whether the current lines came from cloud ASR instead of a subtitle track.
  final RxBool usingAsr = false.obs;

  final Rxn<Subtitle> japaneseTrack = Rxn<Subtitle>();
  final Rxn<Subtitle> chineseTrack = Rxn<Subtitle>();

  final RxBool showFurigana = true.obs;
  final RxBool showRomaji = true.obs;
  final RxBool showPosColors = true.obs;
  final RxBool showTranslation = true.obs;

  Worker? _positionWorker;
  final JapaneseAsrService _asrService = JapaneseAsrService();
  JapaneseAsrCancelToken? _asrCancelToken;
  List<JapaneseSubtitleCue>? _cachedAsrCues;
  bool _starting = false;
  int _runId = 0;

  String get actionLabel {
    if (enabled.value) return '退出日语学习';
    return JapaneseSubtitleService.pickJapaneseSubtitle(_video.subtitles) ==
            null
        ? 'AI 识别日语字幕'
        : '日语学习模式';
  }

  @override
  void onInit() {
    super.onInit();
    _positionWorker = ever<int>(
      _video.plPlayerController.position,
      _onPosition,
    );
  }

  Future<void> start() async {
    if (enabled.value || _starting) return;
    if (!JapaneseMorphAnalyzer.instance.isSupported) {
      SmartDialog.showToast('当前平台暂不支持日语学习模式');
      return;
    }
    _starting = true;
    try {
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
        if (!await _prepareAsr(subtitles)) return;
      } else {
        usingAsr.value = false;
        _cachedAsrCues = null;
        japaneseTrack.value = jp;
        chineseTrack.value = JapaneseSubtitleService.pickChineseSubtitle(
          subtitles,
          exclude: jp,
        );
      }
      enabled.value = true;
    } catch (e) {
      if (!isClosed) SmartDialog.showToast(_describeError(e));
    } finally {
      _starting = false;
    }
    if (enabled.value) {
      await _load();
    }
  }

  Future<bool> _prepareAsr(List<Subtitle> subtitles) async {
    if (_video.isFileSource) {
      SmartDialog.showToast('本地视频暂不支持 AI 语音识别');
      return false;
    }
    final cacheKey = _asrCacheKey;
    if (cacheKey == null) {
      SmartDialog.showToast('当前视频不支持 AI 语音识别');
      return false;
    }

    final cached = await JapaneseAsrCache.load(cacheKey);
    if (isClosed) return false;
    if (cached != null && cached.isNotEmpty) {
      japaneseTrack.value = null;
      chineseTrack.value = JapaneseSubtitleService.pickChineseSubtitle(
        subtitles,
      );
      usingAsr.value = true;
      _cachedAsrCues = cached;
      return true;
    }

    final JapaneseAsrConfig config;
    try {
      config = await JapaneseAsrSettings.load();
    } catch (e) {
      if (!isClosed) SmartDialog.showToast(_describeError(e));
      return false;
    }
    if (isClosed) return false;
    if (!config.isConfigured) {
      await _showAsrSetupDialog();
      return false;
    }
    final confirmed = await _confirmAsr();
    if (!confirmed || isClosed) return false;

    japaneseTrack.value = null;
    chineseTrack.value = JapaneseSubtitleService.pickChineseSubtitle(
      subtitles,
    );
    usingAsr.value = true;
    _cachedAsrCues = null;
    return true;
  }

  Future<void> _showAsrSetupDialog() async {
    final context = Get.context;
    if (context == null) {
      SmartDialog.showToast('请先在设置中配置阿里云百炼 API Host 和 API Key');
      return;
    }
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('尚未配置 AI 语音识别'),
        content: const Text(
          '没有找到日语字幕，且还没有配置 AI 语音识别。\n\n'
          '请到“设置 → 播放器设置 → 日语学习 AI 识别”填写'
          '阿里云百炼 API Host 和 API Key。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('去设置'),
          ),
        ],
      ),
    );
    if (openSettings == true && !isClosed) {
      await Get.to(() => const JapaneseAsrSettingPage());
    }
  }

  Future<bool> _confirmAsr() async {
    final context = Get.context;
    if (context == null) {
      SmartDialog.showToast('当前页面无法显示确认弹窗');
      return false;
    }
    final seconds = _video.plPlayerController.duration.value;
    final costHint = seconds > 0
        ? '本视频约 ${(seconds / 60).ceil()} 分钟，按当前公开价粗算识别费约 '
              '¥${(seconds * 0.00022).toStringAsFixed(2)}。'
        : '按音频时长计费，当前公开价约 ¥0.00022/秒。';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('AI 识别日语字幕'),
        content: Text(
          '当前视频没有日语字幕。\n\n'
          '将提取音频并发送到阿里云百炼进行语音识别。\n'
          '只适用于日语原声；中文音频不会转成日语。\n'
          '识别结果可能有误。\n\n'
          '$costHint',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('开始识别'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> retry() async {
    if (!enabled.value || loading.value) return;
    await _load();
  }

  Future<void> _load() async {
    final runId = ++_runId;
    loading.value = true;
    error.value = null;
    lines.value = null;
    currentIndex.value = -1;
    progress.value = 0;
    total.value = 0;
    status.value = '正在准备…';

    try {
      final List<JapaneseSubtitleCue> sourceCues;
      if (usingAsr.value) {
        sourceCues = await _loadAsrCues(runId);
      } else {
        final jp = japaneseTrack.value;
        if (jp == null) return;
        status.value = '正在加载日语字幕…';
        sourceCues = await JapaneseSubtitleService.loadCues(jp);
      }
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

  Future<List<JapaneseSubtitleCue>> _loadAsrCues(int runId) async {
    final cached = _cachedAsrCues;
    if (cached != null) {
      _cachedAsrCues = null;
      status.value = '正在读取 AI 识别字幕…';
      return cached;
    }

    final cacheKey = _asrCacheKey;
    if (cacheKey == null) {
      throw const FormatException('当前视频不支持 AI 语音识别');
    }
    final diskCache = await JapaneseAsrCache.load(cacheKey);
    if (!_isCurrent(runId)) return const [];
    if (diskCache != null && diskCache.isNotEmpty) {
      status.value = '正在读取 AI 识别字幕…';
      return diskCache;
    }

    final config = await JapaneseAsrSettings.load();
    if (!config.isConfigured) {
      throw const JapaneseAsrException('请先在设置中配置阿里云百炼 API Host 和 API Key');
    }
    final audioUrl = _video.audioUrl?.trim() ?? '';
    final fallbackVideoUrl = _video.videoUrl?.trim() ?? '';
    final sourceUrl = audioUrl.isNotEmpty ? audioUrl : fallbackVideoUrl;
    if (sourceUrl.isEmpty) {
      throw const FormatException('当前视频没有可用的音轨');
    }
    if (sourceUrl.startsWith('edl://')) {
      throw const FormatException('当前视频格式暂不支持 AI 语音识别');
    }

    final token = JapaneseAsrCancelToken();
    _asrCancelToken = token;
    try {
      final cues = await _asrService.transcribe(
        audioUrl: sourceUrl,
        referer: 'https://www.bilibili.com/',
        config: config,
        cancelToken: token,
        onStatus: (value) {
          if (_isCurrent(runId)) status.value = value;
        },
        onProgress: (done, total) {
          if (_isCurrent(runId)) {
            progress.value = done;
            this.total.value = total;
          }
        },
      );
      if (!_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      try {
        await JapaneseAsrCache.save(
          key: cacheKey,
          cues: cues,
          model: config.model,
        );
      } catch (_) {
        // A cache write failure should not throw away a successful result.
      }
      return cues;
    } finally {
      if (identical(_asrCancelToken, token)) {
        _asrCancelToken = null;
      }
    }
  }

  String? get _asrCacheKey {
    if (_video.isFileSource) return null;
    final cid = _video.cid.value;
    if (cid <= 0) return null;
    final bvid = _video.bvid.trim();
    if (bvid.isEmpty && _video.aid <= 0) return null;
    return JapaneseAsrService.cacheKey(
      bvid: bvid,
      aid: _video.aid,
      cid: cid,
    );
  }

  bool _isCurrent(int runId) => runId == _runId && !isClosed;

  void stop() {
    final cancelToken = _asrCancelToken;
    _asrCancelToken = null;
    if (cancelToken != null) {
      unawaited(cancelToken.cancel());
    }
    _cachedAsrCues = null;
    _runId++;
    enabled.value = false;
    loading.value = false;
    usingAsr.value = false;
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
    if (error is QwenAsrException) return error.message;
    if (error is JapaneseAsrException) return error.message;
    if (error is JapaneseAsrSettingsException) return error.message;
    if (error is JapaneseAsrCancelled) return '已取消';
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
    final cancelToken = _asrCancelToken;
    _asrCancelToken = null;
    if (cancelToken != null) {
      unawaited(cancelToken.cancel());
    }
    _runId++;
    _positionWorker?.dispose();
    _positionWorker = null;
    super.onClose();
  }
}
