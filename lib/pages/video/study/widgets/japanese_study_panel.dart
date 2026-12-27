import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/pages/video/study/japanese_study_controller.dart';
import 'package:PiliPlus/pages/video/study/widgets/japanese_study_text.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

/// Body of the “学习” tab on the video page.
///
/// The tab is always visible so study mode no longer replaces the whole
/// introduction/comment area. Tapping the tab starts study mode; the panel
/// itself takes over once analysis has loaded.
class JapaneseStudyTab extends StatelessWidget {
  const JapaneseStudyTab({super.key, required this.controller});

  final JapaneseStudyController controller;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (controller.enabled.value) {
        return JapaneseStudyPanel(controller: controller);
      }
      final starting = controller.starting.value;
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      return ColoredBox(
        color: scheme.surface,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: .min,
              children: [
                Icon(Icons.translate, size: 42, color: scheme.primary),
                const SizedBox(height: 14),
                Text(
                  '日语学习',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  starting
                      ? '正在准备日语学习…'
                      : '按语法句显示原文、翻译和语法讲解。\n'
                            '有日语字幕时直接使用；没有时会先进行 AI 语音识别。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                if (starting)
                  const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  FilledButton.icon(
                    onPressed: controller.start,
                    icon: const Icon(Icons.play_arrow),
                    label: Text(controller.actionLabel),
                  ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// Main panel shown inside the study tab while study mode is active.
class JapaneseStudyPanel extends StatelessWidget {
  const JapaneseStudyPanel({super.key, required this.controller});

  final JapaneseStudyController controller;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!controller.enabled.value) return const SizedBox.shrink();
      final loading = controller.loading.value;
      final error = controller.error.value;
      final lines = controller.lines.value;
      return ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Column(
          children: [
            _StudyHeader(controller: controller),
            Expanded(
              child: loading
                  ? _StudyLoading(controller: controller)
                  : error != null
                  ? _StudyError(controller: controller, message: error)
                  : lines == null
                  ? const SizedBox.shrink()
                  : _StudyContent(controller: controller),
            ),
          ],
        ),
      );
    });
  }
}

class _StudyHeader extends StatelessWidget {
  const _StudyHeader({required this.controller});

  final JapaneseStudyController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Obx(() {
      final jp = controller.japaneseTrack.value;
      final zh = controller.chineseTrack.value;
      final localModel = controller.activeLocalModel.value;
      final jpLabel = controller.usingAsr.value
          ? (controller.activeAsrEngine.value == JapaneseAsrEngine.cloud
                ? 'AI 语音识别（云端）'
                : localModel == null
                ? 'AI 语音识别'
                : 'AI 语音识别（${localModel.shortName}）')
          : jp?.lanDoc ?? jp?.lan ?? '日语';
      final translationSource =
          controller.translationSourceLabel.value ??
          (zh == null ? '未找到中文字幕' : (zh.lanDoc ?? zh.lan));
      final zhLabel = controller.showTranslation.value
          ? translationSource
          : '已隐藏（点“翻译”显示）';
      return DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: .45),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 7, 6, 7),
          child: Row(
            children: [
              Icon(Icons.translate, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '日语学习',
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '原文：$jpLabel · 翻译：$zhLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '退出日语学习',
                visualDensity: VisualDensity.compact,
                onPressed: controller.stop,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _StudyLoading extends StatelessWidget {
  const _StudyLoading({required this.controller});

  final JapaneseStudyController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Obx(() {
      final total = controller.total.value;
      final progress = controller.progress.value;
      final status = controller.status.value ?? '正在准备…';
      final localModel = controller.activeLocalModel.value;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(height: 16),
              Text(
                status,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              if (total > 0) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: 220,
                  child: LinearProgressIndicator(
                    value: progress / total,
                    minHeight: 5,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '$progress / $total',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                switch (controller.activeAsrEngine.value) {
                  JapaneseAsrEngine.local =>
                    localModel == null
                        ? '音频在本机离线识别，字幕分析在本机完成'
                        : '使用本地 ${localModel.shortName} 识别，字幕分析在本机完成',
                  JapaneseAsrEngine.cloud => '音频由阿里云百炼识别，字幕分析在本机完成',
                  _ => '字幕分析在设备本地完成',
                },
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _StudyError extends StatelessWidget {
  const _StudyError({required this.controller, required this.message});

  final JapaneseStudyController controller;
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 36, color: scheme.error),
            const SizedBox(height: 12),
            Text(
              controller.usingAsr.value ? 'AI 字幕生成失败' : '日语字幕处理失败',
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.tonal(
                  onPressed: controller.retry,
                  child: const Text('重试'),
                ),
                OutlinedButton(
                  onPressed: controller.stop,
                  child: const Text('退出'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StudyContent extends StatefulWidget {
  const _StudyContent({required this.controller});

  final JapaneseStudyController controller;

  @override
  State<_StudyContent> createState() => _StudyContentState();
}

class _StudyContentState extends State<_StudyContent> {
  final ScrollController _scrollController = ScrollController();
  final ListController _listController = ListController();
  int _lastScrolledIndex = -1;

  @override
  void dispose() {
    _scrollController.dispose();
    _listController.dispose();
    super.dispose();
  }

  void _maybeFollowCurrent(int currentIndex) {
    if (currentIndex < 0 || currentIndex == _lastScrolledIndex) return;
    _lastScrolledIndex = currentIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scrollController.hasClients ||
          !_listController.isAttached) {
        return;
      }
      _listController.animateToItem(
        index: () => currentIndex,
        scrollController: _scrollController,
        alignment: .32,
        duration: (_) => const Duration(milliseconds: 160),
        curve: (_) => Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Obx(() {
      final lines = controller.lines.value;
      if (lines == null) return const SizedBox.shrink();
      final currentIndex = controller.currentIndex.value;
      final showFurigana = controller.showFurigana.value;
      final showRomaji = controller.showRomaji.value;
      final showPosColors = controller.showPosColors.value;
      final showTranslation = controller.showTranslation.value;
      final showGrammar = controller.showGrammar.value;
      _maybeFollowCurrent(currentIndex);

      final bottomInset = MediaQuery.paddingOf(context).bottom;
      return Column(
        children: [
          _StudyOptions(controller: controller),
          Expanded(
            child: SuperListView.builder(
              controller: _scrollController,
              listController: _listController,
              padding: EdgeInsets.fromLTRB(12, 6, 12, 20 + bottomInset),
              itemCount: lines.length,
              itemBuilder: (context, index) {
                final line = lines[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: JapaneseStudyLineView(
                    key: ValueKey(index),
                    line: line,
                    highlighted: index == currentIndex,
                    liveTokenIndex: index == currentIndex
                        ? controller.currentTokenIndex
                        : null,
                    showFurigana: showFurigana,
                    showRomaji: showRomaji,
                    showPosColors: showPosColors,
                    showTranslation: showTranslation,
                    showGrammar: showGrammar,
                    onTap: () => controller.seekTo(index),
                  ),
                );
              },
            ),
          ),
        ],
      );
    });
  }
}

class _StudyOptions extends StatelessWidget {
  const _StudyOptions({required this.controller});

  final JapaneseStudyController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 2),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _StudyToggle(
            label: '假名',
            selected: controller.showFurigana.value,
            onTap: controller.showFurigana.toggle,
          ),
          _StudyToggle(
            label: '罗马音',
            selected: controller.showRomaji.value,
            onTap: controller.showRomaji.toggle,
          ),
          _StudyToggle(
            label: '词性',
            selected: controller.showPosColors.value,
            onTap: controller.showPosColors.toggle,
          ),
          _StudyToggle(
            label: '翻译',
            selected: controller.showTranslation.value,
            onTap: controller.showTranslation.toggle,
          ),
          _StudyToggle(
            label: '语法',
            selected: controller.showGrammar.value,
            onTap: controller.showGrammar.toggle,
          ),
          IconButton(
            tooltip: '词性标注说明',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: () => _showPosLegend(context),
            icon: const Icon(Icons.info_outline, size: 18),
          ),
        ],
      ),
    );
  }
}

class _StudyToggle extends StatelessWidget {
  const _StudyToggle({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final material = Material(
      color: selected
          ? scheme.primary.withValues(alpha: .18)
          : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? scheme.primary.withValues(alpha: .8)
              : scheme.outlineVariant.withValues(alpha: .8),
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(
                  Icons.check_rounded,
                  size: 13,
                  color: scheme.primary,
                ),
                const SizedBox(width: 3),
              ],
              Text(
                label,
                style: TextStyle(
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: material,
    );
  }
}

void _showPosLegend(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: const Text('词性标注'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final entry in JapanesePosColors.palette.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: entry.value,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const SizedBox(width: 14, height: 14),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${entry.key}（${JapaneseToken.shortPosLabel(entry.key)}）',
                        style: TextStyle(color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                '每个词下方的小字是词性简称（名/动/形/助等）；长按单词可看完整词性、读音和原形。'
                '标点符号等未着色的词没有匹配到上面的词性。',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      );
    },
  );
}

/// Subtitle overlay shown while study mode is active in fullscreen.
class JapaneseStudyOverlay extends StatelessWidget {
  const JapaneseStudyOverlay({
    super.key,
    required this.controller,
    this.bottom = 28,
  });

  final JapaneseStudyController controller;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final lines = controller.lines.value;
      if (lines == null || lines.isEmpty) return const SizedBox.shrink();
      final index = controller.currentIndex.value;
      if (index < 0 || index >= lines.length) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: JapaneseStudyLineView(
              line: lines[index],
              highlighted: false,
              liveTokenIndex: controller.currentTokenIndex,
              showFurigana: controller.showFurigana.value,
              showRomaji: controller.showRomaji.value,
              showPosColors: controller.showPosColors.value,
              showTranslation: controller.showTranslation.value,
              showSuggestions: false,
              dense: true,
              onVideo: true,
              showTime: false,
              backgroundColor: const Color(0xD91A1A1A),
              foregroundColor: Colors.white,
              secondaryColor: Colors.white70,
              padding: const EdgeInsets.fromLTRB(14, 7, 14, 10),
            ),
          ),
        ),
      );
    });
  }
}
