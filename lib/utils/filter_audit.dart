import 'dart:async';

import 'package:PiliPlus/utils/filter_words.dart';
import 'package:flutter/foundation.dart';

/// Route argument used when opening a filtered video from the audit list.
const String skipVideoKeywordFilterArgKey = 'skipVideoKeywordFilter';

class FilterAuditEntry {
  const FilterAuditEntry({required this.source, required this.item});

  final String source;
  final FilteredItemDetail item;
}

/// Records keyword-filter hits from every content surface.
///
/// Records are grouped briefly so one list load does not open many windows,
/// then [onBatch] is notified. The UI shows the current entries in a floating
/// panel until the user closes it.
abstract final class FilterAudit {
  static final ValueNotifier<List<FilterAuditEntry>> entries = ValueNotifier(
    const [],
  );
  static VoidCallback? onBatch;

  static final List<FilterAuditEntry> _pending = [];
  static final Set<String> _seen = {};
  static Timer? _timer;
  static const Duration _batchDelay = Duration(milliseconds: 250);
  static const int _maxEntries = 100;
  static bool _preserveOnNextDismiss = false;
  static bool _autoShowPaused = false;

  static bool matchesBuiltIn({
    required String source,
    required String title,
    required Iterable<({String field, String? text})> fields,
    FilteredVideoRef? video,
  }) {
    final hits = FilterWords.findBuiltInHits(fields);
    if (hits.isEmpty) return false;
    _record(source, title, hits, video: video);
    return true;
  }

  static bool matchesPattern({
    required String source,
    required String title,
    required RegExp regExp,
    required Iterable<({String field, String? text})> fields,
    FilteredVideoRef? video,
  }) {
    final blocked = fields.any((field) {
      final text = field.text;
      return text != null && text.isNotEmpty && regExp.hasMatch(text);
    });
    if (!blocked) return false;
    final hits = FilterWords.findHits(regExp, fields);
    if (hits.isNotEmpty) {
      _record(source, title, hits, video: video);
    }
    return true;
  }

  static void record({
    required String source,
    required FilteredItemDetail item,
  }) {
    _record(source, item.title, item.hits, video: item.video);
  }

  static void _record(
    String source,
    String title,
    List<FilterWordHit> hits, {
    FilteredVideoRef? video,
  }) {
    if (onBatch == null || hits.isEmpty) return;
    final signature =
        '$source\u0000$title\u0000'
        '${hits.map((hit) => '${hit.field}:${hit.word}').join('\u0001')}\u0000'
        '${video?.bvid}\u0000${video?.aid}\u0000${video?.cid}';
    if (!_seen.add(signature)) return;
    _pending.add(
      FilterAuditEntry(
        source: source,
        item: FilteredItemDetail(title: title, hits: hits, video: video),
      ),
    );
    _timer ??= Timer(_batchDelay, _flush);
  }

  static void _flush() {
    _timer = null;
    if (_pending.isEmpty) return;
    final next = [...entries.value, ..._pending];
    entries.value = next.length > _maxEntries
        ? next.sublist(next.length - _maxEntries)
        : next;
    _pending.clear();
    if (!_autoShowPaused) {
      onBatch?.call();
    }
  }

  /// Keeps the current entries when the panel is hidden to open a video.
  static void preserveOnNextDismiss() {
    _preserveOnNextDismiss = true;
  }

  static void cancelPreserveOnNextDismiss() {
    _preserveOnNextDismiss = false;
  }

  /// Handles a panel dismissal. Normal user dismissal clears the audit log.
  static void handlePanelDismiss() {
    if (_preserveOnNextDismiss) {
      _preserveOnNextDismiss = false;
      return;
    }
    clear();
  }

  /// Prevents new filter batches from popping the panel while a video is open.
  static void pauseAutoShow() {
    _autoShowPaused = true;
  }

  static void resumeAutoShow() {
    _autoShowPaused = false;
  }

  static void clear() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    _seen.clear();
    _preserveOnNextDismiss = false;
    _autoShowPaused = false;
    entries.value = const [];
  }
}
