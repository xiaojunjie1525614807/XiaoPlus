import 'dart:async';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/setting/pages/japanese_asr_setting.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_service.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_client.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_common.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
import 'package:PiliPlus/services/japanese/japanese_morph_analyzer.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timeline.dart';
import 'package:PiliPlus/services/japanese/japanese_study_punctuation_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_subtitle_service.dart';
import 'package:PiliPlus/services/japanese/japanese_study_ai_cache.dart';
import 'package:PiliPlus/services/japanese/qwen_asr_client.dart';
import 'package:dio/dio.dart';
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
  final RxInt currentTokenIndex = (-1).obs;
  final RxInt progress = 0.obs;
  final RxInt total = 0.obs;

  /// Whether the current lines came from ASR instead of a subtitle track.
  final RxBool usingAsr = false.obs;

  /// Whether DeepSeek added punctuation to and/or corrected the ASR text.
  final RxBool aiSourceCleaned = false.obs;

  /// ASR engine used for the current run; null when a subtitle track/cache is
  /// being used.
  final Rxn<JapaneseAsrEngine> activeAsrEngine = Rxn<JapaneseAsrEngine>();
  final RxnString translationSourceLabel = RxnString();

  final Rxn<Subtitle> japaneseTrack = Rxn<Subtitle>();
  final Rxn<Subtitle> chineseTrack = Rxn<Subtitle>();

  final RxBool showFurigana = true.obs;
  final RxBool showRomaji = true.obs;
  final RxBool showPosColors = true.obs;
  final RxBool showTranslation = true.obs;
  final RxBool showGrammar = true.obs;

  Timer? _positionTimer;
  final JapaneseAsrService _asrService = JapaneseAsrService();
  JapaneseAsrCancelToken? _asrCancelToken;
  CancelToken? _translationCancelToken;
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
        activeAsrEngine.value = null;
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
      activeAsrEngine.value = null;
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
    final localInstalled = await JapaneseLocalAsrModel.isInstalled();
    if (isClosed) return false;
    final runtime = resolveJapaneseAsrRuntime(
      config: config,
      localModelInstalled: localInstalled,
    );
    if (runtime == null) {
      await _showAsrSetupDialog();
      return false;
    }
    final confirmed = await _confirmAsr(runtime.engine);
    if (!confirmed || isClosed) return false;

    activeAsrEngine.value = runtime.engine;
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
      SmartDialog.showToast('请先在设置中下载本地模型或配置百炼 API');
      return;
    }
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('尚未配置 AI 语音识别'),
        content: const Text(
          '没有找到日语字幕，也没有可用的识别方式。\n\n'
          '请到“设置 → 播放器设置 → 日语学习 AI 识别”：\n'
          '• 下载本地 Moonshine 日语模型（约 135MB，可离线识别）；或\n'
          '• 填写阿里云百炼 API Host 和 API Key。',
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

  Future<bool> _confirmAsr(JapaneseAsrEngine engine) async {
    final context = Get.context;
    if (context == null) {
      SmartDialog.showToast('当前页面无法显示确认弹窗');
      return false;
    }
    final isLocal = engine == JapaneseAsrEngine.local;
    final seconds = _video.plPlayerController.duration.value;
    final costHint = seconds > 0
        ? '本视频约 ${(seconds / 60).ceil()} 分钟，按当前公开价粗算识别费约 '
              '¥${(seconds * 0.00022).toStringAsFixed(2)}。'
        : '按音频时长计费，当前公开价约 ¥0.00022/秒。';
    final content = isLocal
        ? '当前视频没有日语字幕。\n\n'
              '将使用手机本地的 Moonshine 日语模型识别，音频不会发送到云端。\n'
              '若已启用 DeepSeek 自动翻译，识别出的日语文本会发送给 DeepSeek 做文本整理、翻译和语法讲解。\n'
              '只适用于日语原声；中文音频不会转成日语。\n'
              '识别结果可能有误。\n\n'
              '每次开始识别都会加载本地模型，期间请保持 App 在前台。'
        : '当前视频没有日语字幕。\n\n'
              '将提取音频并发送到阿里云百炼进行语音识别。\n'
              '若已启用 DeepSeek 自动翻译，识别出的日语文本会发送给 DeepSeek 做文本整理、翻译和语法讲解。\n'
              '只适用于日语原声；中文音频不会转成日语。\n'
              '识别结果可能有误。\n\n'
              '$costHint';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isLocal ? 'AI 识别日语字幕（本地离线）' : 'AI 识别日语字幕'),
        content: Text(content),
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
    currentTokenIndex.value = -1;
    progress.value = 0;
    total.value = 0;
    translationSourceLabel.value = null;
    aiSourceCleaned.value = false;
    status.value = '正在准备…';
    _stopPositionTimer();

    try {
      List<JapaneseSubtitleCue> sourceCues;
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

      final zh = chineseTrack.value;
      final splitSource = zh == null || usingAsr.value;
      if (splitSource) {
        sourceCues = JapaneseStudyTimeline.splitCues(sourceCues);
        if (!_isCurrent(runId)) return;
      }

      var translations = const <int, String>{};
      var grammarNotes = const <int, String>{};
      if (zh != null) {
        translationSourceLabel.value = zh.lanDoc ?? zh.lan;
        status.value = '正在加载中文字幕…';
        try {
          final rawTranslationCues = await JapaneseSubtitleService.loadCues(
            zh,
          );
          if (!_isCurrent(runId)) return;
          final translationCues = usingAsr.value
              ? JapaneseStudyTimeline.splitCues(rawTranslationCues)
              : rawTranslationCues;
          translations = JapaneseSubtitleService.alignTranslations(
            source: sourceCues,
            translation: translationCues,
          );
        } catch (_) {
          // A missing translation track must not prevent the source text from
          // being shown. The panel tells the user that translation is absent.
          translations = const {};
        }
      } else {
        sourceCues = await _organizeWithDeepSeek(sourceCues, runId);
        if (!_isCurrent(runId)) return;
        sourceCues = JapaneseStudyTimeline.splitCues(sourceCues);
        if (!_isCurrent(runId)) return;
        final aiResult = await _translateWithDeepSeek(sourceCues, runId);
        if (!_isCurrent(runId)) return;
        translations = aiResult.translations;
        grammarNotes = aiResult.grammarNotes;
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
            grammarNote: grammarNotes[i],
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
      _startPositionTimer();
    } catch (e) {
      if (!_isCurrent(runId)) return;
      loading.value = false;
      status.value = null;
      error.value = _describeError(e);
      lines.value = null;
      _stopPositionTimer();
    }
  }

  Future<List<JapaneseSubtitleCue>> _organizeWithDeepSeek(
    List<JapaneseSubtitleCue> sourceCues,
    int runId,
  ) async {
    final JapaneseDeepSeekConfig config;
    try {
      config = await JapaneseDeepSeekSettings.load();
    } catch (_) {
      return sourceCues;
    }
    if (!_isCurrent(runId)) return sourceCues;
    if (!config.autoTranslate || !config.isConfigured) return sourceCues;

    final correctErrors = usingAsr.value && config.correctAsrErrors;
    final selected = <int>[];
    for (var i = 0; i < sourceCues.length; i++) {
      if (correctErrors ||
          JapaneseStudyTimeline.needsPunctuation(sourceCues[i].text)) {
        selected.add(i);
      }
    }
    if (selected.isEmpty) return sourceCues;

    final cacheKey = JapaneseStudyPunctuationCache.cacheKey(
      cues: sourceCues,
      model: config.model,
      correctErrors: correctErrors,
    );
    final cached =
        await JapaneseStudyPunctuationCache.load(cacheKey) ??
        const <int, String>{};
    if (!_isCurrent(runId)) return sourceCues;
    final result = Map<int, String>.from(cached);
    final missing = [
      for (final index in selected)
        if (!result.containsKey(index)) index,
    ];
    if (missing.isNotEmpty) {
      final token = CancelToken();
      _translationCancelToken = token;
      final action = correctErrors ? '整理日语文本' : '自动分句';
      if (_isCurrent(runId)) status.value = '正在用 DeepSeek $action…';
      try {
        final punctuated = await JapaneseDeepSeekClient(config).segment(
          [for (final index in missing) sourceCues[index].text],
          correctErrors: correctErrors,
          cancelToken: token,
          onProgress: (done, total) {
            if (_isCurrent(runId)) {
              status.value = '正在用 DeepSeek $action（$done/$total）…';
            }
          },
        );
        for (var i = 0; i < missing.length; i++) {
          final text = punctuated[i]?.trim() ?? '';
          if (text.isNotEmpty) result[missing[i]] = text;
        }
        try {
          if (result.isNotEmpty) {
            await JapaneseStudyPunctuationCache.save(
              key: cacheKey,
              model: config.model,
              punctuations: result,
            );
          }
        } catch (_) {
          // A cache write failure must not discard successful segmentation.
        }
      } on JapaneseDeepSeekCancelled {
        if (token.isCancelled || !_isCurrent(runId)) {
          throw const JapaneseAsrCancelled();
        }
      } on JapaneseDeepSeekException catch (e) {
        if (token.isCancelled || !_isCurrent(runId)) {
          throw const JapaneseAsrCancelled();
        }
        SmartDialog.showToast('$action失败，先按原文显示：${e.message}');
      } catch (e) {
        if (token.isCancelled || !_isCurrent(runId)) {
          throw const JapaneseAsrCancelled();
        }
        SmartDialog.showToast('$action失败，先按原文显示：$e');
      } finally {
        if (identical(_translationCancelToken, token)) {
          _translationCancelToken = null;
        }
      }
    }
    if (!_isCurrent(runId)) return sourceCues;
    if (result.isEmpty) return sourceCues;
    if (usingAsr.value) aiSourceCleaned.value = true;
    return [
      for (var i = 0; i < sourceCues.length; i++)
        if (result[i] case final text?)
          JapaneseSubtitleCue(
            start: sourceCues[i].start,
            end: sourceCues[i].end,
            text: text,
          )
        else
          sourceCues[i],
    ];
  }

  Future<JapaneseDeepSeekAnalysis> _translateWithDeepSeek(
    List<JapaneseSubtitleCue> sourceCues,
    int runId,
  ) async {
    const empty = JapaneseDeepSeekAnalysis(
      translations: {},
      grammarNotes: {},
    );
    final JapaneseDeepSeekConfig config;
    try {
      config = await JapaneseDeepSeekSettings.load();
    } catch (_) {
      if (_isCurrent(runId)) {
        translationSourceLabel.value = 'DeepSeek 设置读取失败';
      }
      return empty;
    }
    if (!_isCurrent(runId)) return empty;
    if (!config.autoTranslate) {
      translationSourceLabel.value = '未开启自动翻译';
      return empty;
    }
    if (!config.isConfigured) {
      translationSourceLabel.value = '未配置 DeepSeek';
      return empty;
    }

    final cacheKey = JapaneseStudyAiCache.cacheKey(
      cues: sourceCues,
      model: config.model,
      grammar: config.grammarEnabled,
    );
    final cached = await JapaneseStudyAiCache.load(cacheKey);
    if (!_isCurrent(runId)) return empty;
    if (cached != null) {
      translationSourceLabel.value = 'DeepSeek';
      return cached;
    }

    final token = CancelToken();
    _translationCancelToken = token;
    if (_isCurrent(runId)) {
      status.value = '正在用 DeepSeek 翻译和语法分析…';
    }
    try {
      final analysis = await JapaneseDeepSeekClient(config).analyze(
        sourceCues.map((cue) => cue.text).toList(),
        cancelToken: token,
        onProgress: (done, total) {
          if (_isCurrent(runId)) {
            status.value = '正在用 DeepSeek 翻译和语法分析（$done/$total）…';
          }
        },
      );
      if (!_isCurrent(runId)) return empty;
      translationSourceLabel.value = 'DeepSeek';
      try {
        await JapaneseStudyAiCache.save(
          key: cacheKey,
          model: config.model,
          grammar: config.grammarEnabled,
          analysis: analysis,
        );
      } catch (_) {
        // A cache write failure must not discard a successful translation.
      }
      return analysis;
    } on JapaneseDeepSeekCancelled {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      translationSourceLabel.value = '未找到翻译';
      return empty;
    } on JapaneseDeepSeekException catch (e) {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      translationSourceLabel.value = 'DeepSeek 翻译失败';
      SmartDialog.showToast('自动翻译失败：${e.message}');
      return empty;
    } catch (e) {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      translationSourceLabel.value = 'DeepSeek 翻译失败';
      SmartDialog.showToast('自动翻译失败：$e');
      return empty;
    } finally {
      if (identical(_translationCancelToken, token)) {
        _translationCancelToken = null;
      }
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
    final localInstalled = await JapaneseLocalAsrModel.isInstalled();
    if (!_isCurrent(runId)) return const [];
    final runtime = resolveJapaneseAsrRuntime(
      config: config,
      localModelInstalled: localInstalled,
    );
    if (runtime == null) {
      throw const JapaneseAsrException('请先在设置中下载本地模型或配置百炼 API');
    }
    activeAsrEngine.value = runtime.engine;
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
        engine: runtime.engine,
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
          model: runtime.engine == JapaneseAsrEngine.local
              ? JapaneseLocalAsrModel.id
              : config.model,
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
    final translationToken = _translationCancelToken;
    _translationCancelToken = null;
    translationToken?.cancel('cancelled');
    _cachedAsrCues = null;
    _runId++;
    enabled.value = false;
    loading.value = false;
    usingAsr.value = false;
    activeAsrEngine.value = null;
    translationSourceLabel.value = null;
    status.value = null;
    error.value = null;
    lines.value = null;
    currentIndex.value = -1;
    currentTokenIndex.value = -1;
    aiSourceCleaned.value = false;
    progress.value = 0;
    total.value = 0;
    japaneseTrack.value = null;
    chineseTrack.value = null;
    _stopPositionTimer();
  }

  void onVideoChanged() {
    stop();
  }

  void seekTo(int index) {
    final list = lines.value;
    if (list == null || index < 0 || index >= list.length) return;
    _video.plPlayerController.seekTo(list[index].start);
  }

  void _startPositionTimer() {
    _stopPositionTimer();
    _refreshPositionFromPlayer();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
      if (!enabled.value || lines.value == null) return;
      _refreshPositionFromPlayer();
    });
  }

  void _stopPositionTimer() {
    _positionTimer?.cancel();
    _positionTimer = null;
  }

  void _refreshPositionFromPlayer() {
    final player = _video.plPlayerController;
    final precise = player.positionInMilliseconds;
    final fallback = player.position.value * 1000;
    final milliseconds = precise > 0 ? precise : fallback;
    _updatePosition(Duration(milliseconds: milliseconds));
  }

  void _updatePosition(Duration position) {
    final list = lines.value;
    if (list == null || list.isEmpty) {
      if (currentIndex.value != -1) currentIndex.value = -1;
      if (currentTokenIndex.value != -1) currentTokenIndex.value = -1;
      return;
    }
    final index = JapaneseSubtitleService.lineIndexAt(
      list,
      position,
    );
    if (index != currentIndex.value) currentIndex.value = index;
    final tokenIndex = index >= 0 && index < list.length
        ? JapaneseStudyTimeline.tokenIndexAt(
            line: list[index],
            position: position,
          )
        : -1;
    if (tokenIndex != currentTokenIndex.value) {
      currentTokenIndex.value = tokenIndex;
    }
  }

  static String _describeError(Object error) {
    if (error is QwenAsrException) return error.message;
    if (error is JapaneseDeepSeekException) return error.message;
    if (error is JapaneseDeepSeekSettingsException) return error.message;
    if (error is JapaneseLocalAsrException) return error.message;
    if (error is JapaneseLocalAsrCancelled) return '已取消';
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
    final translationToken = _translationCancelToken;
    _translationCancelToken = null;
    translationToken?.cancel('cancelled');
    _runId++;
    _stopPositionTimer();
    super.onClose();
  }
}
