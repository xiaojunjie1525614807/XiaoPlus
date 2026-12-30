import 'dart:async';

import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/utils/filter_audit.dart';
import 'package:PiliPlus/utils/filter_words.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

const String keywordFilterDetailTag = 'video_keyword_filter_details';
const String filterAuditDetailTag = 'keyword_filter_audit_details';

/// Shows a floating panel explaining which forced words matched and where.
void showKeywordFilterDetails(List<FilterWordHit> hits) {
  if (hits.isEmpty) return;
  SmartDialog.show(
    tag: keywordFilterDetailTag,
    keepSingle: true,
    bindPage: false,
    alignment: Alignment.bottomCenter,
    animationType: SmartAnimationType.centerFade_otherSlide,
    usePenetrate: true,
    clickMaskDismiss: true,
    builder: (context) => KeywordFilterDetails(hits: hits),
  );
}

void showFilterAuditDetails() {
  if (FilterAudit.entries.value.isEmpty) return;
  if (SmartDialog.checkExist(tag: filterAuditDetailTag)) return;
  SmartDialog.show(
    tag: filterAuditDetailTag,
    keepSingle: true,
    alignment: Alignment.bottomCenter,
    animationType: SmartAnimationType.centerFade_otherSlide,
    usePenetrate: true,
    clickMaskDismiss: true,
    onDismiss: FilterAudit.handlePanelDismiss,
    builder: (context) => const FilterAuditDetails(),
  );
}

bool _openingAuditVideo = false;

Future<void> _openAuditVideo(FilterAuditEntry entry) async {
  if (_openingAuditVideo) return;
  final video = entry.item.video;
  if (video == null) return;
  _openingAuditVideo = true;
  try {
    var cid = video.cid;
    final resolved = cid == null
        ? await SearchHttp.ab2cWithDimension(
            aid: video.aid,
            bvid: video.bvid,
          )
        : null;
    cid ??= resolved?.cid;
    if (cid == null) {
      SmartDialog.showToast('无法获取视频信息');
      return;
    }
    if (!SmartDialog.checkExist(tag: filterAuditDetailTag)) return;

    FilterAudit.pauseAutoShow();
    FilterAudit.preserveOnNextDismiss();
    final dismissFuture = SmartDialog.dismiss(tag: filterAuditDetailTag);
    await dismissFuture;

    final title = video.title?.isNotEmpty == true
        ? video.title
        : entry.item.title;
    final navigation = PageUtils.toVideoPage(
      bvid: video.bvid,
      aid: video.aid,
      cid: cid,
      cover: video.cover,
      title: title,
      dimension: resolved?.dimension,
      extraArguments: const {skipVideoKeywordFilterArgKey: true},
    );
    if (navigation == null) {
      FilterAudit.resumeAutoShow();
      showFilterAuditDetails();
      return;
    }
    unawaited(
      navigation
          .then<void>((_) {}, onError: (Object _, StackTrace _) {})
          .whenComplete(() {
            FilterAudit.resumeAutoShow();
            if (FilterAudit.entries.value.isNotEmpty) {
              showFilterAuditDetails();
            }
          }),
    );
  } catch (e) {
    FilterAudit.resumeAutoShow();
    FilterAudit.cancelPreserveOnNextDismiss();
    SmartDialog.showToast('无法打开视频：$e');
    if (FilterAudit.entries.value.isNotEmpty) {
      showFilterAuditDetails();
    }
  } finally {
    _openingAuditVideo = false;
  }
}

class KeywordFilterDetails extends StatelessWidget {
  const KeywordFilterDetails({super.key, required this.hits});

  final List<FilterWordHit> hits;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        0,
        12,
        MediaQuery.paddingOf(context).bottom + 14,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 360),
        child: Material(
          color: scheme.surfaceContainerHigh,
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.filter_alt_off_outlined,
                        size: 20,
                        color: scheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '关键词过滤详情',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => SmartDialog.dismiss(
                          tag: keywordFilterDetailTag,
                        ),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '命中内置强制词 ${hits.length} 处',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < hits.length; i++) ...[
                            if (i > 0) const Divider(height: 15),
                            _KeywordFilterHit(hit: hits[i]),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '参与过滤：主标题、简介、UP 主、系列标题、标签',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.outline,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FilterAuditDetails extends StatelessWidget {
  const FilterAuditDetails({super.key, this.onOpenEntry});

  final Future<void> Function(FilterAuditEntry entry)? onOpenEntry;

  Widget _buildEntry(BuildContext context, FilterAuditEntry entry) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final video = entry.item.video;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                entry.source,
                style: TextStyle(
                  color: scheme.onTertiaryContainer,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                entry.item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (video != null) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: scheme.outline,
              ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        for (final hit in entry.item.hits)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: _KeywordFilterHit(hit: hit),
          ),
      ],
    );
    if (video == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        (onOpenEntry ?? _openAuditVideo)(entry);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ValueListenableBuilder<List<FilterAuditEntry>>(
      valueListenable: FilterAudit.entries,
      builder: (context, entries, _) {
        if (entries.isEmpty) return const SizedBox.shrink();
        final hitCount = entries.fold<int>(
          0,
          (sum, entry) => sum + entry.item.hits.length,
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            0,
            12,
            MediaQuery.paddingOf(context).bottom + 14,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 480),
            child: Material(
              color: scheme.surfaceContainerHigh,
              elevation: 8,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.filter_alt_off_outlined,
                            size: 20,
                            color: scheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '关键词过滤详情',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭',
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              FilterAudit.clear();
                              SmartDialog.dismiss(tag: filterAuditDetailTag);
                            },
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '已过滤 ${entries.length} 条 · 命中关键词 $hitCount 处',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < entries.length; i++) ...[
                                if (i > 0) const Divider(height: 18),
                                _buildEntry(context, entries[i]),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '点按带 › 的条目进入视频（本次关键词过滤不拦截）；'
                        '关闭后清空记录。',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _KeywordFilterHit extends StatelessWidget {
  const _KeywordFilterHit({required this.hit});

  final FilterWordHit hit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            hit.field,
            style: TextStyle(
              color: scheme.onSecondaryContainer,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '命中「${hit.word}」',
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                hit.snippet,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
