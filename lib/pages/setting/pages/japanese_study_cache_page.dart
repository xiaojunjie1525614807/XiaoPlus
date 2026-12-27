import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/services/japanese/japanese_study_cache_cleaner.dart';
import 'package:PiliPlus/services/japanese/japanese_study_cache_inspector.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Lists videos with a local AI-recognition cache and shows which ASR model
/// has a matching DeepSeek analysis cache for the current settings.
class JapaneseStudyCachePage extends StatefulWidget {
  const JapaneseStudyCachePage({super.key});

  @override
  State<JapaneseStudyCachePage> createState() => _JapaneseStudyCachePageState();
}

class _JapaneseStudyCachePageState extends State<JapaneseStudyCachePage> {
  late Future<JapaneseStudyCacheInspection> _inspection;
  final Map<String, Future<String?>> _titleFutures = {};
  String? _clearingVideoKey;

  @override
  void initState() {
    super.initState();
    _inspection = JapaneseStudyCacheInspector.inspect();
  }

  Future<String?> _titleFor(JapaneseStudyVideoRecord video) {
    final stored = video.title;
    if (stored != null && stored.isNotEmpty) {
      return Future<String?>.value(stored);
    }
    final bvid = video.bvid;
    if (bvid == null || !bvid.startsWith('BV')) {
      return Future<String?>.value(null);
    }
    return _titleFutures.putIfAbsent(bvid, () async {
      try {
        final result = await VideoHttp.videoIntro(bvid: bvid);
        if (result case Success(:final response)) {
          return response.title;
        }
      } catch (_) {}
      return null;
    });
  }

  Future<void> _openVideo(JapaneseStudyVideoRecord video) async {
    final cid = video.cid;
    if (cid == null || cid <= 0) {
      SmartDialog.showToast('缺少视频分P信息，无法打开');
      return;
    }
    final bvid = video.bvid;
    final aid = video.aid;
    if ((bvid == null || bvid.isEmpty) && (aid == null || aid <= 0)) {
      SmartDialog.showToast('缺少视频信息，无法打开');
      return;
    }
    try {
      if (video.videoType == VideoType.pgc.name) {
        final seasonId = video.seasonId;
        final epId = video.epId;
        if (seasonId == null && epId == null) {
          SmartDialog.showToast('缺少番剧信息，无法打开');
          return;
        }
        await PageUtils.viewPgc(seasonId: seasonId, epId: epId);
        return;
      }
      if (video.videoType == VideoType.pugv.name) {
        await PageUtils.viewPugv(
          seasonId: video.seasonId,
          epId: video.epId,
          aid: video.aid,
        );
        return;
      }
      final navigation = PageUtils.toVideoPage(
        videoType: VideoType.ugc,
        aid: aid,
        bvid: bvid,
        cid: cid,
        epId: video.epId,
        seasonId: video.seasonId,
        pgcType: video.pgcType,
        cover: video.cover,
        title: video.title,
      );
      if (navigation != null) await navigation;
    } catch (e) {
      SmartDialog.showToast('打开视频失败：$e');
    }
  }

  Future<void> _clearVideo(JapaneseStudyVideoRecord video) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('清除这个视频的缓存'),
          content: Text(
            '将删除“${video.preview}”的全部 AI 识别结果，以及已保存的语法分句、'
            '翻译、上下文读音/汉字建议和语法讲解缓存。\n\n'
            '已下载的语音模型和 DeepSeek 设置不会受影响。下次打开这个视频会重新识别，'
            '可能需要等待，云端识别还可能产生费用。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('清除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _clearingVideoKey = video.videoKey);
    try {
      String? model;
      try {
        model = (await JapaneseDeepSeekSettings.load()).model;
      } catch (_) {
        // ASR and tagged DeepSeek caches can still be cleared without settings.
      }
      await JapaneseStudyCacheCleaner.clearVideo(
        video: video,
        deepSeekModel: model,
      );
      if (!mounted) return;
      SmartDialog.showToast('已清除这个视频的缓存');
      setState(() {
        _clearingVideoKey = null;
        _inspection = JapaneseStudyCacheInspector.inspect();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _clearingVideoKey = null);
      SmartDialog.showToast('清除缓存失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('AI 识别记录'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () {
              setState(() {
                _inspection = JapaneseStudyCacheInspector.inspect();
              });
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<JapaneseStudyCacheInspection>(
        future: _inspection,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || snapshot.data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '读取缓存记录失败：${snapshot.error ?? '未知错误'}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            );
          }
          final inspection = snapshot.data!;
          if (inspection.videos.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  '还没有 AI 识别记录。\n'
                  '先打开一个没有日语字幕的视频，点击“AI 识别日语字幕”。',
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            );
          }
          final analyzedCount = inspection.videos
              .where((video) => video.analyzed)
              .length;
          return ViewInsetsSafeArea(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              itemCount: inspection.videos.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${inspection.videos.length} 个视频 · $analyzedCount 个已分析',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        inspection.deepSeekReady
                            ? '按当前 DeepSeek 设置与分句规则（${inspection.deepSeekModel}，'
                                  '语法${inspection.grammarEnabled ? '开' : '关'}）判断。'
                                  '同一视频切换识别模型后会分开显示；分句规则变化后旧分析会显示未分析，'
                                  '重新打开视频即可更新。点击条目可打开视频，卡片内可单独清除这个视频的缓存。'
                            : 'DeepSeek 未配置或未开启翻译与读音分析，当前只显示 AI 识别缓存。'
                                  '配置后可按当前设置查看分析状态。点击条目可打开视频，'
                                  '卡片内可单独清除这个视频的缓存。',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  );
                }
                final video = inspection.videos[index - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _VideoRecordCard(
                    video: video,
                    titleFuture: _titleFor(video),
                    clearing: _clearingVideoKey == video.videoKey,
                    onTap: () => _openVideo(video),
                    onClear: () => _clearVideo(video),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _VideoRecordCard extends StatelessWidget {
  const _VideoRecordCard({
    required this.video,
    required this.titleFuture,
    required this.clearing,
    required this.onTap,
    required this.onClear,
  });

  final JapaneseStudyVideoRecord video;
  final Future<String?> titleFuture;
  final bool clearing;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    video.analyzed
                        ? Icons.check_circle_outline
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: video.analyzed ? scheme.primary : scheme.outline,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: FutureBuilder<String?>(
                      future: titleFuture,
                      builder: (context, snapshot) {
                        final title = snapshot.data;
                        return Text(
                          title != null && title.trim().isNotEmpty
                              ? title.trim()
                              : video.preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: scheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final model in video.models)
                    _ModelStatusChip(
                      label: model.modelLabel,
                      analyzed: model.analyzed,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '最近识别：${_formatTime(video.updatedAt)}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: clearing ? null : onClear,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                    icon: clearing
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delete_outline, size: 16),
                    label: Text(clearing ? '清除中…' : '清除缓存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatTime(DateTime time) {
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

class _ModelStatusChip extends StatelessWidget {
  const _ModelStatusChip({
    required this.label,
    required this.analyzed,
  });

  final String label;
  final bool analyzed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = analyzed ? scheme.primary : scheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color:
            (analyzed
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest)
                .withValues(alpha: analyzed ? 0.65 : 0.7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              analyzed
                  ? Icons.check_circle_outline
                  : Icons.radio_button_unchecked,
              size: 12,
              color: foreground,
            ),
            const SizedBox(width: 4),
            Text(
              '$label · ${analyzed ? '已分析' : '未分析'}',
              style: TextStyle(
                color: foreground,
                fontSize: 11,
                fontWeight: analyzed ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
