import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:dio/dio.dart';

class QwenAsrException implements Exception {
  const QwenAsrException(
    this.message, {
    this.statusCode,
    this.retryable = false,
  });

  final String message;
  final int? statusCode;
  final bool retryable;

  @override
  String toString() => message;
}

/// Calls the OpenAI-compatible Qwen3-ASR-Flash endpoint.
class QwenAsrClient {
  QwenAsrClient(this._config, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              sendTimeout: const Duration(seconds: 120),
              receiveTimeout: const Duration(seconds: 120),
            ),
          );

  final JapaneseAsrConfig _config;
  final Dio _dio;

  static const String _language = 'ja';

  Future<String> recognizeUint8List(
    Uint8List audioBytes, {
    CancelToken? cancelToken,
    String mimeType = 'audio/wav',
  }) async {
    final dataUri = 'data:$mimeType;base64,${base64Encode(audioBytes)}';
    final body = <String, dynamic>{
      'model': _config.model,
      'messages': <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'content': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'input_audio',
              'input_audio': <String, dynamic>{'data': dataUri},
            },
          ],
        },
      ],
      'stream': false,
      'asr_options': <String, dynamic>{'language': _language},
    };

    try {
      final response = await _dio.post<Object?>(
        _config.chatCompletionsUrl,
        data: body,
        options: Options(
          headers: <String, Object>{
            'Authorization': 'Bearer ${_config.apiKey}',
            'Content-Type': Headers.jsonContentType,
          },
          responseType: ResponseType.json,
        ),
        cancelToken: cancelToken,
      );
      return parseResponse(response.data);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      throw _fromDioException(e);
    }
  }

  static String parseResponse(Object? data) {
    if (data is! Map) {
      throw const FormatException('无法解析语音识别结果');
    }

    final error = data['error'];
    if (error != null) {
      throw QwenAsrException(_errorMessage(error) ?? '语音识别请求失败');
    }

    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const QwenAsrException('语音识别结果为空');
    }
    final first = choices.first;
    if (first is! Map) {
      throw const FormatException('无法解析语音识别结果');
    }
    final message = first['message'];
    if (message is! Map) {
      throw const FormatException('无法解析语音识别结果');
    }
    return extractText(message['content']);
  }

  /// Accepts both the plain string form and the content-list form returned by
  /// some OpenAI-compatible gateways.
  static String extractText(Object? content) {
    String text;
    if (content is String) {
      text = content;
    } else if (content is List) {
      final parts = <String>[];
      for (final item in content) {
        if (item is String) {
          parts.add(item);
        } else if (item is Map) {
          final part = item['text'] ?? item['content'];
          if (part is String) parts.add(part);
        }
      }
      text = parts.join();
    } else if (content is Map) {
      final part = content['text'] ?? content['content'];
      text = part is String ? part : '';
    } else {
      text = '';
    }
    return text
        .replaceAll(RegExp(r'<\|[^>]*\|>'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  QwenAsrException _fromDioException(DioException e) {
    final statusCode = e.response?.statusCode;
    if (statusCode != null) {
      final serverMessage = _errorMessage(e.response?.data);
      final suffix = serverMessage == null ? '' : '：$serverMessage';
      return switch (statusCode) {
        401 => const QwenAsrException(
          '百炼 API Key 无效或已过期，请检查设置',
          statusCode: 401,
        ),
        403 => const QwenAsrException(
          '百炼接口拒绝访问，请检查 API Key 权限',
          statusCode: 403,
        ),
        404 => const QwenAsrException(
          'API Host 或模型不可用，请检查设置',
          statusCode: 404,
        ),
        429 => const QwenAsrException(
          '请求过于频繁或额度不足，请稍后重试',
          statusCode: 429,
          retryable: true,
        ),
        >= 500 => QwenAsrException(
          '百炼服务暂时不可用（HTTP $statusCode）',
          statusCode: statusCode,
          retryable: true,
        ),
        _ => QwenAsrException(
          '百炼接口返回错误（HTTP $statusCode）$suffix',
          statusCode: statusCode,
        ),
      };
    }

    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => const QwenAsrException(
        '百炼请求超时，请检查网络后重试',
        retryable: true,
      ),
      DioExceptionType.connectionError => const QwenAsrException(
        '无法连接百炼服务，请检查网络',
        retryable: true,
      ),
      DioExceptionType.badCertificate => const QwenAsrException(
        '百炼服务证书校验失败',
      ),
      _ => QwenAsrException(
        '百炼请求失败${e.message == null ? '' : '：${e.message}'}',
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
