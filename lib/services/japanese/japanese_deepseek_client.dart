import 'dart:convert';

import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:dio/dio.dart';

typedef JapaneseReadingBatchCallback = Future<void> Function(
  List<JapaneseReadingInput> batch,
  Map<int, JapaneseReadingSuggestion> suggestions,
);

/// Calls DeepSeek's OpenAI-compatible chat completions API for translation and
/// short grammar explanations.
class JapaneseDeepSeekClient {
  JapaneseDeepSeekClient(this._config, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              sendTimeout: const Duration(seconds: 120),
              receiveTimeout: const Duration(seconds: 180),
            ),
          );

  final JapaneseDeepSeekConfig _config;
  final Dio _dio;

  static const int _maxItemsPerBatch = 12;
  static const int _maxCharsPerBatch = 3500;

  Future<JapaneseDeepSeekAnalysis> analyze(
    List<String> texts, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
  }) async {
    final indexed = <int, String>{};
    for (var i = 0; i < texts.length; i++) {
      final text = texts[i].trim();
      if (text.isNotEmpty) indexed[i] = text;
    }
    if (indexed.isEmpty) {
      return const JapaneseDeepSeekAnalysis(
        translations: {},
        grammarNotes: {},
      );
    }

    final batches = _buildBatches(indexed);
    final translations = <int, String>{};
    final grammarNotes = <int, String>{};
    for (var i = 0; i < batches.length; i++) {
      if (cancelToken?.isCancelled ?? false) {
        throw const JapaneseDeepSeekCancelled();
      }
      final batch = batches[i];
      final result = await _requestBatch(batch, cancelToken: cancelToken);
      translations.addAll(result.translations);
      grammarNotes.addAll(result.grammarNotes);
      onProgress?.call(i + 1, batches.length);
    }
    return JapaneseDeepSeekAnalysis(
      translations: translations,
      grammarNotes: grammarNotes,
    );
  }

  /// Finds sentence boundaries in long, unpunctuated ASR text.
  ///
  /// The model only inserts a boundary marker; the returned segments must
  /// reconstruct the original text exactly. Entries that change characters,
  /// add punctuation or fail to split are omitted.
  Future<Map<int, List<String>>> segment(
    List<String> texts, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
  }) async {
    final indexed = <int, String>{};
    for (var i = 0; i < texts.length; i++) {
      final text = texts[i].trim();
      if (text.isNotEmpty) indexed[i] = text;
    }
    if (indexed.isEmpty) return const {};

    final batches = _buildBatches(indexed);
    final result = <int, List<String>>{};
    for (var i = 0; i < batches.length; i++) {
      if (cancelToken?.isCancelled ?? false) {
        throw const JapaneseDeepSeekCancelled();
      }
      final batch = batches[i];
      result.addAll(
        await _requestSegmentBatch(
          batch,
          cancelToken: cancelToken,
        ),
      );
      onProgress?.call(i + 1, batches.length);
    }
    return result;
  }

  /// Groups consecutive fragments into complete grammatical sentences.
  ///
  /// Returns indexes into [texts]. The grouping never changes the text of a
  /// fragment; it only decides which neighboring fragments belong together.
  Future<List<List<int>>?> group(
    List<String> texts, {
    CancelToken? cancelToken,
  }) async {
    if (texts.isEmpty) return const [];
    final items = [
      for (var i = 0; i < texts.length; i++)
        <String, Object>{'id': i, 'text': texts[i]},
    ];
    const systemPrompt =
        '你是日语语法分句助手。输入 JSON items，按顺序给出连续的日语字幕/语音识别片段，'
        '每项含 id 和 text。片段可能在一句话中间被字幕或识别切碎，也可能包含若干分句。'
        '请把属于同一个完整语法句的连续片段合并成一组：从句或中途换气的片段如果属于同一句，'
        '应合并；不要合并两个语义完整的独立句子。不能拆分任何片段，不能改写、增加或删除文字，'
        '所有 id 必须按原顺序完整出现一次。'
        '只输出 JSON，不要输出解释或 Markdown：'
        '{"groups":[{"ids":[0]},{"ids":[1,2]}]}。';
    final decoded = await _requestItems(
      systemPrompt: systemPrompt,
      items: items,
      cancelToken: cancelToken,
    );
    return parseGroups(decoded, texts.length);
  }

  /// Suggests context-aware readings and kanji spellings for tokenized lines.
  ///
  /// The model may only propose changes to the supplied tokens; it is not
  /// allowed to add or remove tokens or rewrite the sentence.
  Future<Map<int, JapaneseReadingSuggestion>> suggestReadings(
    List<JapaneseReadingInput> lines, {
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
    JapaneseReadingBatchCallback? onBatch,
  }) async {
    final inputs = [
      for (final line in lines)
        if (line.text.trim().isNotEmpty && line.tokens.isNotEmpty) line,
    ];
    if (inputs.isEmpty) return const {};

    final batches = _buildReadingBatches(inputs);
    final result = <int, JapaneseReadingSuggestion>{};
    for (var i = 0; i < batches.length; i++) {
      if (cancelToken?.isCancelled ?? false) {
        throw const JapaneseDeepSeekCancelled();
      }
      final batch = batches[i];
      final decoded = await _requestItems(
        systemPrompt: _readingSystemPrompt,
        items: [
          for (final line in batch) line.toJson(),
        ],
        cancelToken: cancelToken,
      );
      final batchResult = parseReadingSuggestions(decoded, batch);
      result.addAll(batchResult);
      if (onBatch != null) {
        await onBatch(batch, batchResult);
      }
      onProgress?.call(i + 1, batches.length);
    }
    return result;
  }

  static const String _readingSystemPrompt =
      '你是日语学习词典编辑。输入 JSON items：每个 item 是一句日语'
      '（可能来自语音识别）以及本地词典切分出的 tokens（i、text、reading、pos）。'
      '请结合整句上下文，只返回需要修正的 token：'
      '1. 对含汉字的 token，如果它在句中的读音不是 reading，给出正确的平假名读音'
      '（reading 字段）。'
      '2. 如果某个 token 的汉字写法明显是语音识别的同音误识别，或更合适使用汉字，'
      '给出建议的完整词形（kanji 字段）。'
      '不要修改 token 数量和顺序。不要给助词、助动词、标点提出汉字建议；'
      '不要仅仅因为能写成汉字就修改，只在有把握且影响理解时建议。'
      '不要翻译，不要解释。reading 只能使用平假名（可以包含长音符），'
      '助词等假名词保持原样，不要把「は」写成「わ」。'
      'kanji 建议只替换该 token，不要包含相邻 token。'
      '只输出 JSON：'
      '{"items":[{"id":0,"tokens":[{"i":0,"reading":"きょう","kanji":"今日"}]}]}。'
      '没有需要修改的 token 时，该 item 返回空 tokens。';

  /// Parses and validates [suggestReadings] output.
  static Map<int, JapaneseReadingSuggestion> parseReadingSuggestions(
    Object? decoded,
    List<JapaneseReadingInput> inputs,
  ) {
    final byId = {for (final input in inputs) input.id: input};
    final rawItems = decoded is Map ? decoded['items'] : decoded;
    if (rawItems is! List) {
      throw const JapaneseDeepSeekException('DeepSeek 读音分析结果格式不正确');
    }
    final result = <int, JapaneseReadingSuggestion>{};
    for (final rawItem in rawItems) {
      if (rawItem is! Map) continue;
      final rawId = rawItem['id'];
      final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
      final input = id == null ? null : byId[id];
      if (id == null || input == null) continue;
      final rawTokens = rawItem['tokens'];
      if (rawTokens is! List) continue;
      final readings = <int, String>{};
      final kanji = <int, String>{};
      for (final rawToken in rawTokens) {
        if (rawToken is! Map) continue;
        final rawIndex = rawToken['i'] ?? rawToken['id'];
        final index = rawIndex is int
            ? rawIndex
            : int.tryParse(rawIndex?.toString() ?? '');
        if (index == null || index < 0 || index >= input.tokens.length) {
          continue;
        }
        final reading =
            (rawToken['reading'] ?? rawToken['kana'])?.toString().trim() ?? '';
        if (reading.isNotEmpty) readings[index] = reading;
        final suggested =
            (rawToken['kanji'] ?? rawToken['surface'] ?? rawToken['text'])
                ?.toString()
                .trim() ??
            '';
        if (suggested.isNotEmpty) kanji[index] = suggested;
      }
      if (readings.isNotEmpty || kanji.isNotEmpty) {
        result[id] = JapaneseReadingSuggestion(
          readings: readings,
          kanji: kanji,
        );
      }
    }
    return result;
  }

  List<List<JapaneseReadingInput>> _buildReadingBatches(
    List<JapaneseReadingInput> lines,
  ) {
    const maxItems = 6;
    const maxChars = 5000;
    final batches = <List<JapaneseReadingInput>>[];
    var current = <JapaneseReadingInput>[];
    var currentChars = 0;
    for (final line in lines) {
      final length = jsonEncode(line.toJson()).length;
      if (current.isNotEmpty &&
          (current.length >= maxItems || currentChars + length > maxChars)) {
        batches.add(current);
        current = [];
        currentChars = 0;
      }
      current.add(line);
      currentChars += length;
    }
    if (current.isNotEmpty) batches.add(current);
    return batches;
  }

  /// Parses and validates a grouping produced by [group].
  static List<List<int>>? parseGroups(Object? decoded, int itemCount) {
    if (itemCount < 0) return null;
    final rawGroups = decoded is Map
        ? (decoded['groups'] ?? decoded['items'])
        : decoded;
    if (rawGroups is! List) return null;

    final groups = <List<int>>[];
    var expected = 0;
    for (final rawGroup in rawGroups) {
      final Object? rawIds;
      if (rawGroup is Map) {
        rawIds =
            rawGroup['ids'] ??
            rawGroup['id'] ??
            rawGroup['indices'] ??
            rawGroup['group'];
      } else if (rawGroup is List || rawGroup is int) {
        rawIds = rawGroup;
      } else {
        return null;
      }
      if (rawIds is! List && rawIds is! int) return null;
      final ids = rawIds is List ? rawIds : [rawIds as int];
      if (ids.isEmpty) return null;
      final group = <int>[];
      for (final rawId in ids) {
        final id = switch (rawId) {
          int value => value,
          String value => int.tryParse(value),
          _ => null,
        };
        if (id == null || id != expected) return null;
        group.add(id);
        expected++;
      }
      groups.add(group);
    }
    if (expected != itemCount) return null;
    return groups;
  }

  List<List<MapEntry<int, String>>> _buildBatches(
    Map<int, String> indexed,
  ) {
    final grouped = <List<MapEntry<int, String>>>[];
    var current = <MapEntry<int, String>>[];
    var currentChars = 0;
    for (final entry in indexed.entries) {
      final length = entry.value.length;
      if (current.isNotEmpty &&
          (current.length >= _maxItemsPerBatch ||
              currentChars + length > _maxCharsPerBatch)) {
        grouped.add(current);
        current = [];
        currentChars = 0;
      }
      current.add(entry);
      currentChars += length;
    }
    if (current.isNotEmpty) grouped.add(current);
    return grouped;
  }

  Future<JapaneseDeepSeekAnalysis> _requestBatch(
    List<MapEntry<int, String>> entries, {
    CancelToken? cancelToken,
  }) async {
    final items = [
      for (final entry in entries)
        <String, Object>{'id': entry.key, 'text': entry.value},
    ];
    final grammarPrompt = _config.grammarEnabled
        ? '用一到两句简洁中文说明核心语法/句型（助词、时态、敬语、固定搭配等），不要逐词罗列。'
        : '';
    final grammarField = _config.grammarEnabled ? ', "grammar": "简短语法讲解"' : '';
    final systemPrompt =
        '你是专业的日语字幕翻译和语法分析助手。请处理用户提供的每个片段（JSON items，每项含 id 和 text）。'
        '每个片段都要给出自然、准确的简体中文翻译，忠实于原文，不要补充原文没有的信息。'
        '如果输入明显包含语音识别的同音错误，可以按上下文理解，但不要编造。'
        '$grammarPrompt'
        '只输出 JSON，不要输出 Markdown 代码块。格式：'
        '{"items":[{"id":0,"translation":"简体中文翻译"$grammarField}]}'
        ' id 必须与输入一致。';

    final decoded = await _requestItems(
      systemPrompt: systemPrompt,
      items: items,
      cancelToken: cancelToken,
    );
    final rawItems = decoded['items'];
    if (rawItems is! List) {
      throw const JapaneseDeepSeekException('DeepSeek 翻译结果格式不正确');
    }
    final translations = <int, String>{};
    final grammarNotes = <int, String>{};
    for (final item in rawItems) {
      if (item is! Map) continue;
      final rawId = item['id'];
      final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
      if (id == null) continue;
      final translation = item['translation']?.toString().trim() ?? '';
      if (translation.isNotEmpty) translations[id] = translation;
      final grammar =
          (item['grammar'] ?? item['grammar_note'])?.toString().trim() ?? '';
      if (grammar.isNotEmpty) grammarNotes[id] = grammar;
    }
    if (translations.isEmpty) {
      throw const JapaneseDeepSeekException('DeepSeek 未返回可用翻译');
    }
    return JapaneseDeepSeekAnalysis(
      translations: translations,
      grammarNotes: grammarNotes,
    );
  }

  Future<Map<int, List<String>>> _requestSegmentBatch(
    List<MapEntry<int, String>> entries, {
    CancelToken? cancelToken,
  }) async {
    final expected = {
      for (final entry in entries) entry.key: entry.value,
    };
    final items = [
      for (final entry in entries)
        <String, Object>{'id': entry.key, 'text': entry.value},
    ];
    const systemPrompt =
        '你是专业的日语字幕分句助手。用户提供的是缺少标点的日语语音识别文本。'
        '请只判断自然句子边界，在所有适合断开的地方插入分隔符 |||。'
        '必须完整保留原文的所有字词、顺序、已有的标点和空格；'
        '不要翻译、不要纠错、不要改写，也不要增加或删除任何字符（分隔符除外）。'
        '如果一段文字中有语义或语气已经完整结束的地方，就插入分隔符；不要省略所有分隔符。'
        '不要输出解释或 Markdown，只输出 JSON：'
        '{"items":[{"id":0,"text":"原句1|||原句2"}]}，id 必须与输入一致。';

    final decoded = await _requestItems(
      systemPrompt: systemPrompt,
      items: items,
      cancelToken: cancelToken,
    );
    final rawItems = decoded['items'];
    if (rawItems is! List) {
      throw const JapaneseDeepSeekException('DeepSeek 分句结果格式不正确');
    }
    final result = <int, List<String>>{};
    for (final item in rawItems) {
      if (item is! Map) continue;
      final rawId = item['id'];
      final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
      final marked = item['text']?.toString().trim() ?? '';
      final source = expected[id];
      if (id == null || source == null || marked.isEmpty) continue;
      final normalized = marked.replaceAll(RegExp(r'\s*\|\|\|\s*'), '|||');
      if (normalized.replaceAll('|||', '') != source.trim()) continue;
      final segments = [
        for (final segment in normalized.split('|||'))
          if (segment.trim().isNotEmpty) segment.trim(),
      ];
      if (segments.length < 2) continue;
      result[id] = segments;
    }
    return result;
  }

  Future<Map<String, dynamic>> _requestItems({
    required String systemPrompt,
    required List<Map<String, Object>> items,
    CancelToken? cancelToken,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (cancelToken?.isCancelled ?? false) {
        throw const JapaneseDeepSeekCancelled();
      }
      try {
        final response = await _dio.post<Object?>(
          _config.chatCompletionsUrl,
          data: <String, dynamic>{
            'model': _config.model,
            'messages': <Map<String, String>>[
              <String, String>{'role': 'system', 'content': systemPrompt},
              <String, String>{
                'role': 'user',
                'content': jsonEncode(<String, Object>{'items': items}),
              },
            ],
            'temperature': 0.2,
            'stream': false,
            'response_format': <String, String>{'type': 'json_object'},
          },
          options: Options(
            headers: <String, Object>{
              'Authorization': 'Bearer ${_config.apiKey}',
              'Content-Type': Headers.jsonContentType,
            },
            responseType: ResponseType.json,
          ),
          cancelToken: cancelToken,
        );
        return _decodeResponse(response.data);
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel ||
            (cancelToken?.isCancelled ?? false)) {
          throw const JapaneseDeepSeekCancelled();
        }
        final error = _fromDioException(e);
        lastError = error;
        if (!error.retryable || attempt == 2) {
          throw error;
        }
      } on JapaneseDeepSeekException catch (e) {
        lastError = e;
        if (!e.retryable || attempt == 2) {
          rethrow;
        }
      } catch (e) {
        throw JapaneseDeepSeekException('DeepSeek 请求失败：$e');
      }
      await Future<void>.delayed(
        Duration(milliseconds: 500 * (1 << attempt)),
      );
    }
    throw lastError is JapaneseDeepSeekException
        ? lastError
        : const JapaneseDeepSeekException('DeepSeek 请求失败');
  }

  Map<String, dynamic> _decodeResponse(Object? data) {
    if (data is! Map) {
      throw const JapaneseDeepSeekException(
        '无法解析 DeepSeek 响应',
        retryable: true,
      );
    }
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      final error = data['error'];
      throw JapaneseDeepSeekException(
        _errorMessage(error) ?? 'DeepSeek 返回空结果',
      );
    }
    final first = choices.first;
    if (first is! Map) {
      throw const JapaneseDeepSeekException(
        '无法解析 DeepSeek 响应',
        retryable: true,
      );
    }
    final message = first['message'];
    final content = message is Map ? message['content'] : null;
    final raw = _extractText(content);
    if (raw.isEmpty) {
      throw const JapaneseDeepSeekException(
        'DeepSeek 返回了空文本',
        retryable: true,
      );
    }

    var jsonText = raw.trim();
    if (jsonText.startsWith('```')) {
      jsonText = jsonText.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
      jsonText = jsonText.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = jsonText.indexOf('{');
    final end = jsonText.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const JapaneseDeepSeekException(
        'DeepSeek 未返回 JSON 结果',
        retryable: true,
      );
    }

    Object? decoded;
    try {
      decoded = jsonDecode(jsonText.substring(start, end + 1));
    } catch (_) {
      throw const JapaneseDeepSeekException(
        '无法解析 DeepSeek 返回结果',
        retryable: true,
      );
    }
    if (decoded is! Map) {
      throw const JapaneseDeepSeekException(
        '无法解析 DeepSeek 返回结果',
        retryable: true,
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  static String _extractText(Object? content) {
    if (content is String) return content;
    if (content is List) {
      final parts = <String>[];
      for (final item in content) {
        if (item is String) {
          parts.add(item);
        } else if (item is Map) {
          final text = item['text'] ?? item['content'];
          if (text is String) parts.add(text);
        }
      }
      return parts.join();
    }
    if (content is Map) {
      final text = content['text'] ?? content['content'];
      return text is String ? text : '';
    }
    return '';
  }

  JapaneseDeepSeekException _fromDioException(DioException e) {
    final statusCode = e.response?.statusCode;
    if (statusCode != null) {
      final serverMessage = _errorMessage(e.response?.data);
      final suffix = serverMessage == null ? '' : '：$serverMessage';
      return switch (statusCode) {
        401 => const JapaneseDeepSeekException(
          'DeepSeek API Key 无效或已过期，请检查设置',
          statusCode: 401,
        ),
        402 || 403 => JapaneseDeepSeekException(
          'DeepSeek 拒绝访问或额度不足$suffix',
          statusCode: statusCode,
        ),
        404 => const JapaneseDeepSeekException(
          'DeepSeek Base URL 或模型不可用，请检查设置',
          statusCode: 404,
        ),
        429 => const JapaneseDeepSeekException(
          'DeepSeek 请求过于频繁或额度不足，请稍后重试',
          statusCode: 429,
          retryable: true,
        ),
        >= 500 => JapaneseDeepSeekException(
          'DeepSeek 服务暂时不可用（HTTP $statusCode）',
          statusCode: statusCode,
          retryable: true,
        ),
        _ => JapaneseDeepSeekException(
          'DeepSeek 接口返回错误（HTTP $statusCode）$suffix',
          statusCode: statusCode,
        ),
      };
    }
    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => const JapaneseDeepSeekException(
        'DeepSeek 请求超时，请检查网络后重试',
        retryable: true,
      ),
      DioExceptionType.connectionError => const JapaneseDeepSeekException(
        '无法连接 DeepSeek，请检查网络',
        retryable: true,
      ),
      DioExceptionType.badCertificate => const JapaneseDeepSeekException(
        'DeepSeek 服务证书校验失败',
      ),
      _ => JapaneseDeepSeekException(
        'DeepSeek 请求失败${e.message == null ? '' : '：${e.message}'}',
        retryable: true,
      ),
    };
  }

  static String? _errorMessage(Object? error) {
    if (error is Map) {
      final nested = error['error'];
      if (nested is Map) {
        final message = nested['message'];
        if (message is String && message.trim().isNotEmpty) {
          return _truncate(message.trim());
        }
      }
      final message = error['message'];
      if (message is String && message.trim().isNotEmpty) {
        return _truncate(message.trim());
      }
    }
    return null;
  }

  static String _truncate(String value) {
    const maxLength = 200;
    return value.length <= maxLength
        ? value
        : '${value.substring(0, maxLength)}…';
  }
}
