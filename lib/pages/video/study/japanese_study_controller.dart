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
import 'package:PiliPlus/services/japanese/japanese_study_segmentation_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_grouping_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timing.dart';
import 'package:PiliPlus/services/japanese/japanese_subtitle_service.dart';
import 'package:PiliPlus/services/japanese/japanese_study_ai_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_reading.dart';
import 'package:PiliPlus/services/japanese/japanese_study_reading_cache.dart';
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
  final RxBool starting = false.obs;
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

  /// ASR engine used for the current run; null when a subtitle track/cache is
  /// being used.
  final Rxn<JapaneseAsrEngine> activeAsrEngine = Rxn<JapaneseAsrEngine>();
  final Rxn<JapaneseLocalAsrModel> activeLocalModel =
      Rxn<JapaneseLocalAsrModel>();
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
  JapaneseAsrRuntime? _preparedRuntime;
  JapaneseAsrConfig? _preparedAsrConfig;
  String? _preparedAsrCacheKey;
  int _runId = 0;

  String get actionLabel {
    if (enabled.value) return '退出日语学习';
    return JapaneseSubtitleService.pickJapaneseSubtitle(_video.subtitles) ==
            null
        ? 'AI 识别日语字幕'
        : '日语学习模式';
  }

  Future<void> start() async {
    if (enabled.value || starting.value) return;
    if (!JapaneseMorphAnalyzer.instance.isSupported) {
      SmartDialog.showToast('当前平台暂不支持日语学习模式');
      return;
    }
    starting.value = true;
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
        activeLocalModel.value = null;
        _cachedAsrCues = null;
        _preparedRuntime = null;
        _preparedAsrConfig = null;
        _preparedAsrCacheKey = null;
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
      starting.value = false;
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
    if (_asrBaseCacheKey == null) {
      SmartDialog.showToast('当前视频不支持 AI 语音识别');
      return false;
    }

    final JapaneseAsrConfig config;
    try {
      config = await JapaneseAsrSettings.load();
    } catch (e) {
      if (!isClosed) SmartDialog.showToast(_describeError(e));
      return false;
    }
    if (isClosed) return false;
    final selectedLocalModel = JapaneseLocalAsrModel.byId(
      config.localModelId,
    );
    final runtime = await resolveJapaneseAsrRuntimeFromDevice(config);
    if (isClosed) return false;
    if (runtime == null) {
      await _showAsrSetupDialog(config, selectedLocalModel);
      return false;
    }
    final cacheKey = _asrCacheKeyFor(runtime);
    if (cacheKey == null) {
      SmartDialog.showToast('当前视频不支持 AI 语音识别');
      return false;
    }
    final cached = await JapaneseAsrCache.load(cacheKey);
    if (isClosed) return false;
    var useCache = cached != null && cached.isNotEmpty;
    var timingRefreshConfirmed = false;
    if (cached != null &&
        cached.isNotEmpty &&
        runtime.engine == JapaneseAsrEngine.local &&
        (runtime.localModel?.supportsTokenTimings ?? false) &&
        !_hasTokenTiming(cached)) {
      final refresh = await _confirmTimingRefresh();
      if (isClosed) return false;
      if (refresh == true) {
        useCache = false;
        timingRefreshConfirmed = true;
      }
    }
    if (!useCache && !timingRefreshConfirmed) {
      final confirmed = await _confirmAsr(
        runtime,
        config,
        selectedLocalModel,
      );
      if (!confirmed || isClosed) return false;
    }

    _preparedRuntime = runtime;
    _preparedAsrConfig = config;
    _preparedAsrCacheKey = cacheKey;
    _cachedAsrCues = useCache ? cached : null;
    activeAsrEngine.value = runtime.engine;
    activeLocalModel.value = runtime.localModel;
    japaneseTrack.value = null;
    chineseTrack.value = JapaneseSubtitleService.pickChineseSubtitle(
      subtitles,
    );
    usingAsr.value = true;
    return true;
  }

  bool _hasTokenTiming(List<JapaneseSubtitleCue> cues) {
    if (cues.isEmpty) return false;
    for (final cue in cues) {
      if (cue.timing == null || cue.timing!.isEmpty) return false;
    }
    return true;
  }

  Future<bool?> _confirmTimingRefresh() async {
    final context = Get.context;
    if (context == null) return false;
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('旧识别缓存没有逐词时间'),
        content: const Text(
          '这个视频的识别结果来自旧版本。有背景音乐时，原来的单词高亮和自动滚动'
          '只是按字数估算，可能不准。\n\n'
          '重新在本地识别一次可以取得逐词时间轴。这里只会重新进行语音识别；'
          '识别文本不变时，已有的翻译和语法讲解缓存会继续复用。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('暂用旧缓存'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('重新识别'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAsrSetupDialog(
    JapaneseAsrConfig config,
    JapaneseLocalAsrModel selectedLocalModel,
  ) async {
    final context = Get.context;
    if (context == null) {
      SmartDialog.showToast('请先在设置中下载本地模型或配置百炼 API');
      return;
    }
    final reason = switch (config.engine) {
      JapaneseAsrEngine.local =>
        '当前识别方式是“本地离线”，但所选模型 '
            '${selectedLocalModel.shortName} 尚未下载。',
      JapaneseAsrEngine.cloud => '云端百炼尚未配置 API Host 或 API Key。',
      JapaneseAsrEngine.auto => '没有已下载的本地模型，也没有配置云端识别。',
    };
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('尚未配置 AI 语音识别'),
        content: SingleChildScrollView(
          child: Text(
            '没有找到日语字幕，也没有可用的识别方式。\n\n'
            '$reason\n\n'
            '请到“设置 → 播放器设置 → 日语学习 AI 识别”：\n'
            '• 下载本地模型：Moonshine（最轻，约 135 MB）、Kanaria（快速，约 274 MB）'
            '或 Haas-ja v1.5（高精度，约 866 MB）；\n'
            '• 或填写阿里云百炼 API Host 和 API Key；\n'
            '• 自动模式会使用已安装的本地模型。',
          ),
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

  Future<bool> _confirmAsr(
    JapaneseAsrRuntime runtime,
    JapaneseAsrConfig config,
    JapaneseLocalAsrModel selectedLocalModel,
  ) async {
    final context = Get.context;
    if (context == null) {
      SmartDialog.showToast('当前页面无法显示确认弹窗');
      return false;
    }
    final localModel = runtime.localModel;
    final isLocal = runtime.engine == JapaneseAsrEngine.local;
    if (isLocal && localModel == null) {
      SmartDialog.showToast('未找到可用的本地识别模型');
      return false;
    }
    final seconds = _video.plPlayerController.duration.value;
    final costHint = seconds > 0
        ? '本视频约 ${(seconds / 60).ceil()} 分钟，按当前公开价粗算识别费约 '
              '¥${(seconds * 0.00022).toStringAsFixed(2)}。'
        : '按音频时长计费，当前公开价约 ¥0.00022/秒。';
    final fallbackNote =
        isLocal && localModel != null && localModel.id != config.localModelId
        ? '当前选择的是 ${selectedLocalModel.shortName}，但它尚未下载；'
              '自动模式暂时改用 ${localModel.shortName}。\n\n'
        : '';
    final localDescription = isLocal
        ? (localModel!.isFast
              ? '${localModel.shortName}（快速轻量）'
              : '${localModel.shortName}（高精度，识别会比 Moonshine 慢，'
                    '可能更耗电）')
        : '';
    final content = isLocal
        ? '当前视频没有日语字幕。\n\n'
              '$fallbackNote'
              '将使用手机本地的 $localDescription 识别，音频不会发送到云端。\n'
              '若已启用 DeepSeek 自动翻译，识别出的日语文本会发送给 DeepSeek 整理语法句、翻译、按上下文选读音并做语法讲解。\n'
              '只适用于日语原声；中文音频不会转成日语。\n'
              '识别结果可能有误。\n\n'
              '每次开始识别都会加载本地模型，期间请保持 App 在前台。'
        : '当前视频没有日语字幕。\n\n'
              '将提取音频并发送到阿里云百炼进行语音识别。\n'
              '若已启用 DeepSeek 自动翻译，识别出的日语文本会发送给 DeepSeek 整理语法句、翻译、按上下文选读音并做语法讲解。\n'
              '只适用于日语原声；中文音频不会转成日语。\n'
              '识别结果可能有误。\n\n'
              '$costHint';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          isLocal ? 'AI 识别日语字幕（${localModel!.shortName}）' : 'AI 识别日语字幕',
        ),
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
      final timedSources = usingAsr.value
          ? List<JapaneseSubtitleCue>.from(sourceCues)
          : const <JapaneseSubtitleCue>[];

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
        sourceCues = await _segmentWithDeepSeek(sourceCues, runId);
        if (!_isCurrent(runId)) return;
        sourceCues = await _groupSentencesWithDeepSeek(sourceCues, runId);
        if (!_isCurrent(runId)) return;
        final aiResult = await _translateWithDeepSeek(sourceCues, runId);
        if (!_isCurrent(runId)) return;
        // Keep cache keys based on the original recognized text; only smooth
        // the punctuation that is shown for the already-grouped sentence.
        sourceCues = JapaneseStudyTimeline.replaceInteriorPeriods(sourceCues);
        translations = aiResult.translations;
        grammarNotes = aiResult.grammarNotes;
      }
      if (!_isCurrent(runId)) return;

      final timedCharacters = JapaneseStudyTiming.alignCharacters(
        timedSources: timedSources,
        finalCues: sourceCues,
      );

      status.value = '正在初始化日语词典（首次使用会慢一些）…';
      final analyzer = JapaneseMorphAnalyzer.instance;
      await analyzer.ensureInitialized();
      if (!_isCurrent(runId)) return;

      total.value = sourceCues.length;
      final tokenized = <List<JapaneseToken>>[];
      for (var i = 0; i < sourceCues.length; i++) {
        if (!_isCurrent(runId)) return;
        tokenized.add(await analyzer.analyze(sourceCues[i].text));
        if (!_isCurrent(runId)) return;
        progress.value = i + 1;
        status.value = '正在分析 ${i + 1}/${sourceCues.length}…';
        if (i % 8 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      if (zh == null) {
        final suggestions = await _analyzeReadingSuggestions(
          sourceCues,
          tokenized,
          runId,
        );
        if (!_isCurrent(runId)) return;
        if (suggestions != null) {
          for (var i = 0; i < tokenized.length; i++) {
            tokenized[i] = JapaneseStudyReading.applySuggestions(
              tokenized[i],
              suggestions[i],
            );
          }
        }
      }
      if (!_isCurrent(runId)) return;

      status.value = '正在整理学习卡片…';
      final result = <JapaneseStudyLine>[];
      for (var i = 0; i < sourceCues.length; i++) {
        if (!_isCurrent(runId)) return;
        final cue = sourceCues[i];
        final tokens = tokenized[i];
        final characterTimes = timedCharacters?[i];
        final tokenStarts = characterTimes == null
            ? null
            : JapaneseStudyTiming.tokenStarts(
                text: cue.text,
                tokens: tokens,
                characterTimes: characterTimes,
              );
        Duration? firstTimedCharacter;
        if (characterTimes != null) {
          for (final time in characterTimes) {
            if (time != null) {
              firstTimedCharacter = time;
              break;
            }
          }
        }
        result.add(
          JapaneseStudyLine(
            start: firstTimedCharacter ?? cue.start,
            end: cue.end,
            text: cue.text,
            tokens: tokens,
            tokenStarts: tokenStarts,
            translation: translations[i],
            grammarNote: grammarNotes[i],
          ),
        );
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

  Future<List<JapaneseSubtitleCue>> _segmentWithDeepSeek(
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

    final selected = <int>[];
    for (var i = 0; i < sourceCues.length; i++) {
      if (JapaneseStudyTimeline.needsSegmentation(sourceCues[i].text)) {
        selected.add(i);
      }
    }
    if (selected.isEmpty) return sourceCues;

    final cacheKey = JapaneseStudySegmentationCache.cacheKey(
      cues: sourceCues,
      model: config.model,
    );
    final cached =
        await JapaneseStudySegmentationCache.load(cacheKey) ??
        const <int, List<String>>{};
    if (!_isCurrent(runId)) return sourceCues;
    final result = Map<int, List<String>>.from(cached);
    final missing = [
      for (final index in selected)
        if (!result.containsKey(index)) index,
    ];
    if (missing.isNotEmpty) {
      final token = CancelToken();
      _translationCancelToken = token;
      if (_isCurrent(runId)) status.value = '正在用 DeepSeek 自动分句…';
      try {
        final segments = await JapaneseDeepSeekClient(config).segment(
          [for (final index in missing) sourceCues[index].text],
          cancelToken: token,
          onProgress: (done, total) {
            if (_isCurrent(runId)) {
              status.value = '正在用 DeepSeek 自动分句（$done/$total）…';
            }
          },
        );
        for (var i = 0; i < missing.length; i++) {
          final parts = segments[i];
          result[missing[i]] = parts != null && parts.length > 1
              ? parts
              : [sourceCues[missing[i]].text];
        }
        try {
          if (result.isNotEmpty) {
            await JapaneseStudySegmentationCache.save(
              key: cacheKey,
              model: config.model,
              segments: result,
              videoKey: _asrBaseCacheKey,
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
        SmartDialog.showToast('自动分句失败，先按原文显示：${e.message}');
      } catch (e) {
        if (token.isCancelled || !_isCurrent(runId)) {
          throw const JapaneseAsrCancelled();
        }
        SmartDialog.showToast('自动分句失败，先按原文显示：$e');
      } finally {
        if (identical(_translationCancelToken, token)) {
          _translationCancelToken = null;
        }
      }
    }
    if (!_isCurrent(runId)) return sourceCues;
    return JapaneseStudyTimeline.applySegments(sourceCues, result);
  }

  Future<List<JapaneseSubtitleCue>> _groupSentencesWithDeepSeek(
    List<JapaneseSubtitleCue> sourceCues,
    int runId,
  ) async {
    if (sourceCues.length < 2) return sourceCues;
    final JapaneseDeepSeekConfig config;
    try {
      config = await JapaneseDeepSeekSettings.load();
    } catch (_) {
      return sourceCues;
    }
    if (!_isCurrent(runId)) return sourceCues;
    if (!config.autoTranslate || !config.isConfigured) return sourceCues;

    final cacheKey = JapaneseStudyGroupingCache.cacheKey(
      cues: sourceCues,
      model: config.model,
    );
    final cached = await JapaneseStudyGroupingCache.load(cacheKey);
    if (!_isCurrent(runId)) return sourceCues;
    if (cached != null) {
      return JapaneseStudyTimeline.applySentenceGroups(sourceCues, cached);
    }

    final token = CancelToken();
    _translationCancelToken = token;
    if (_isCurrent(runId)) status.value = '正在用 DeepSeek 整理语法句…';
    try {
      final groups = await JapaneseDeepSeekClient(config).group(
        sourceCues.map((cue) => cue.text).toList(),
        cancelToken: token,
      );
      if (!_isCurrent(runId)) return sourceCues;
      if (groups == null || groups.isEmpty) {
        SmartDialog.showToast('自动语法分句失败，先按当前分段显示');
        return sourceCues;
      }
      try {
        await JapaneseStudyGroupingCache.save(
          key: cacheKey,
          model: config.model,
          itemCount: sourceCues.length,
          groups: groups,
          videoKey: _asrBaseCacheKey,
        );
      } catch (_) {
        // A cache write failure must not discard successful grouping.
      }
      return JapaneseStudyTimeline.applySentenceGroups(sourceCues, groups);
    } on JapaneseDeepSeekCancelled {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      return sourceCues;
    } on JapaneseDeepSeekException catch (e) {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      SmartDialog.showToast('自动语法分句失败，先按当前分段显示：${e.message}');
      return sourceCues;
    } catch (e) {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      SmartDialog.showToast('自动语法分句失败，先按当前分段显示：$e');
      return sourceCues;
    } finally {
      if (identical(_translationCancelToken, token)) {
        _translationCancelToken = null;
      }
    }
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
      translationSourceLabel.value = 'DeepSeek（缓存）';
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
          videoKey: _asrBaseCacheKey,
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

  Future<Map<int, JapaneseReadingSuggestion>?> _analyzeReadingSuggestions(
    List<JapaneseSubtitleCue> sourceCues,
    List<List<JapaneseToken>> tokens,
    int runId,
  ) async {
    if (!_isCurrent(runId)) return null;
    final JapaneseDeepSeekConfig config;
    try {
      config = await JapaneseDeepSeekSettings.load();
    } catch (_) {
      return null;
    }
    if (!_isCurrent(runId)) return null;
    if (!config.canAutoTranslate) return null;

    final inputs = <JapaneseReadingInput>[];
    for (var i = 0; i < sourceCues.length; i++) {
      if (tokens[i].isEmpty) continue;
      inputs.add(
        JapaneseReadingInput(
          id: i,
          text: sourceCues[i].text,
          tokens: [
            for (var j = 0; j < tokens[i].length; j++)
              JapaneseReadingTokenInput(
                index: j,
                text: tokens[i][j].surface,
                reading: tokens[i][j].reading,
                partOfSpeech: tokens[i][j].partOfSpeech,
              ),
          ],
        ),
      );
    }
    if (inputs.isEmpty) return null;
    final videoKey = _asrBaseCacheKey;

    final cacheKey = JapaneseStudyReadingCache.cacheKey(
      lines: inputs,
      model: config.model,
    );
    final cached = await JapaneseStudyReadingCache.loadForLines(
      lines: inputs,
      model: config.model,
    );
    if (!_isCurrent(runId)) return null;
    if (cached != null && cached.processedIds == null) {
      // Completed caches written before per-batch checkpoints. Copy them to
      // the stable content key so future entries find them immediately.
      try {
        await JapaneseStudyReadingCache.save(
          key: cacheKey,
          model: config.model,
          suggestions: cached.suggestions,
          processedIds: {for (final input in inputs) input.id},
          videoKey: videoKey,
        );
      } catch (_) {
        // A failed migration must not stop us from using the cached result.
      }
      return cached.suggestions;
    }

    final suggestions = Map<int, JapaneseReadingSuggestion>.from(
      cached?.suggestions ?? const {},
    );
    final processedIds = <int>{...?cached?.processedIds};
    final missing = [
      for (final input in inputs)
        if (!processedIds.contains(input.id)) input,
    ];
    if (missing.isEmpty) return suggestions;

    final token = CancelToken();
    _translationCancelToken = token;
    if (_isCurrent(runId)) {
      status.value = '正在用 DeepSeek 按上下文核对读音和汉字…';
    }
    try {
      await JapaneseDeepSeekClient(config).suggestReadings(
        missing,
        cancelToken: token,
        onProgress: (done, total) {
          if (_isCurrent(runId)) {
            status.value = '正在用 DeepSeek 按上下文核对读音和汉字（$done/$total）…';
          }
        },
        onBatch: (batch, batchSuggestions) async {
          suggestions.addAll(batchSuggestions);
          processedIds.addAll(batch.map((line) => line.id));
          try {
            await JapaneseStudyReadingCache.save(
              key: cacheKey,
              model: config.model,
              suggestions: suggestions,
              processedIds: processedIds,
              videoKey: videoKey,
            );
          } catch (_) {
            // A failed checkpoint must not discard completed batches.
          }
        },
      );
      if (!_isCurrent(runId)) return null;
      return suggestions;
    } on JapaneseDeepSeekCancelled {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      return null;
    } on JapaneseDeepSeekException catch (e) {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      SmartDialog.showToast('上下文读音分析失败，先使用词典读音：${e.message}');
      return null;
    } catch (e) {
      if (token.isCancelled || !_isCurrent(runId)) {
        throw const JapaneseAsrCancelled();
      }
      SmartDialog.showToast('上下文读音分析失败，先使用词典读音：$e');
      return null;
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

    final cacheKey = _preparedAsrCacheKey;
    final runtime = _preparedRuntime;
    final config = _preparedAsrConfig;
    if (cacheKey == null || runtime == null || config == null) {
      throw const JapaneseAsrException('请重新进入日语学习模式');
    }
    activeAsrEngine.value = runtime.engine;
    activeLocalModel.value = runtime.localModel;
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
        localModel: runtime.localModel,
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
              ? runtime.localModel!.id
              : config.model,
          title: _videoTitle,
          bvid: _video.bvid,
          cid: _video.cid.value,
          aid: _video.aid,
          cover: _video.cover.value,
          videoType: _video.videoType.name,
          epId: _video.epId,
          seasonId: _video.seasonId,
          pgcType: _video.pgcType,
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

  String? get _asrBaseCacheKey {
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

  String? get _videoTitle {
    final raw = _video.args['title'];
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    try {
      final title = _video.isUgc
          ? _video.ugcIntroCtr.videoDetail.value.title
          : _video.pgcIntroCtr.videoDetail.value.title;
      if (title != null && title.trim().isNotEmpty) return title.trim();
    } catch (_) {}
    return null;
  }

  String? _asrCacheKeyFor(JapaneseAsrRuntime runtime) {
    final base = _asrBaseCacheKey;
    if (base == null) return null;
    final variant = runtime.cacheVariant.trim();
    return variant.isEmpty ? base : '${base}_$variant';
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
    activeLocalModel.value = null;
    translationSourceLabel.value = null;
    status.value = null;
    error.value = null;
    lines.value = null;
    currentIndex.value = -1;
    currentTokenIndex.value = -1;
    progress.value = 0;
    total.value = 0;
    japaneseTrack.value = null;
    chineseTrack.value = null;
    _preparedRuntime = null;
    _preparedAsrConfig = null;
    _preparedAsrCacheKey = null;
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
