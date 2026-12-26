import 'dart:convert';

import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timeline.dart';
import 'package:dio/dio.dart';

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

  /// Organizes recognized text for study lines.
  ///
  /// It adds sentence punctuation and, when [correctErrors] is true, may repair
  /// obvious ASR errors. Returns a map from input item index to the revised
  /// Japanese text. Implausible rewrites are omitted.
  Future<Map<int, String>> segment(
    List<String> texts, {
    bool correctErrors = false,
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
    final result = <int, String>{};
    for (var i = 0; i < batches.length; i++) {
      if (cancelToken?.isCancelled ?? false) {
        throw const JapaneseDeepSeekCancelled();
      }
      final batch = batches[i];
      result.addAll(
        await _requestSegmentBatch(
          batch,
          correctErrors: correctErrors,
          cancelToken: cancelToken,
        ),
      );
      onProgress?.call(i + 1, batches.length);
    }
    return result;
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

  Future<Map<int, String>> _requestSegmentBatch(
    List<MapEntry<int, String>> entries, {
    required bool correctErrors,
    CancelToken? cancelToken,
  }) async {
    final expected = {
      for (final entry in entries) entry.key: entry.value,
    };
    final items = [
      for (final entry in entries)
        <String, Object>{'id': entry.key, 'text': entry.value},
    ];
    final revisionPrompt = correctErrors
        ? '同时根据语法和上下文修正明显的语音识别错误（同音错字、错用助词、明显不成立的词）。'
              '拿不准的人名、专有名词、俚语和说话人特有的表达不要改；不要翻译，也不要为了通顺而大幅改写。'
        : '不要改写、增删词语；语音识别可能有同音错误，也不要修正，只添加或调整标点。';
    final systemPrompt =
        '你是专业的日语字幕整理助手。用户提供的是日语语音识别文本，可能缺少标点，也可能有识别错误。'
        '请补上自然的句末标点（。！？）和必要的逗号，'
        '把连续的话切成适合字幕学习的自然句子。'
        '$revisionPrompt'
        '不要解释。'
        '如果一段文字中有语义或语气已经完整结束的地方，就断成新句；不要只在整段末尾加一个句号。'
        '只输出 JSON，不要输出 Markdown 代码块。格式：'
        '{"items":[{"id":0,"text":"补好标点的日语"}]}，id 必须与输入一致。';

    final decoded = await _requestItems(
      systemPrompt: systemPrompt,
      items: items,
      cancelToken: cancelToken,
    );
    final rawItems = decoded['items'];
    if (rawItems is! List) {
      throw const JapaneseDeepSeekException('DeepSeek 分句结果格式不正确');
    }
    final result = <int, String>{};
    for (final item in rawItems) {
      if (item is! Map) continue;
      final rawId = item['id'];
      final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
      final text = item['text']?.toString().trim() ?? '';
      final source = expected[id];
      if (id == null || source == null || text.isEmpty) continue;
      final plausible = correctErrors
          ? JapaneseStudyTimeline.isPlausibleRevision(source, text)
          : JapaneseStudyTimeline.punctuationFingerprint(text) ==
                JapaneseStudyTimeline.punctuationFingerprint(source);
      if (!plausible) {
        continue;
      }
      result[id] = text;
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
