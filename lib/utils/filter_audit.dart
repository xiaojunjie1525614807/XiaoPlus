import 'dart:async';

import 'package:PiliPlus/utils/filter_words.dart';
import 'package:flutter/foundation.dart';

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

  static bool matchesBuiltIn({
    required String source,
    required String title,
    required Iterable<({String field, String? text})> fields,
  }) {
    final hits = FilterWords.findBuiltInHits(fields);
    if (hits.isEmpty) return false;
    _record(source, title, hits);
    return true;
  }

  static bool matchesPattern({
    required String source,
    required String title,
    required RegExp regExp,
    required Iterable<({String field, String? text})> fields,
  }) {
    final blocked = fields.any((field) {
      final text = field.text;
      return text != null && text.isNotEmpty && regExp.hasMatch(text);
    });
    if (!blocked) return false;
    final hits = FilterWords.findHits(regExp, fields);
    if (hits.isNotEmpty) {
      _record(source, title, hits);
    }
    return true;
  }

  static void record({
    required String source,
    required FilteredItemDetail item,
  }) {
    _record(source, item.title, item.hits);
  }

  static void _record(String source, String title, List<FilterWordHit> hits) {
    if (onBatch == null || hits.isEmpty) return;
    final signature =
        '$source\u0000$title\u0000'
        '${hits.map((hit) => '${hit.field}:${hit.word}').join('\u0001')}';
    if (!_seen.add(signature)) return;
    _pending.add(
      FilterAuditEntry(
        source: source,
        item: FilteredItemDetail(title: title, hits: hits),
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
    onBatch?.call();
  }

  static void clear() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    _seen.clear();
    entries.value = const [];
  }
}
