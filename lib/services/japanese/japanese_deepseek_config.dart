import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Configuration for the DeepSeek translation and grammar-assistance layer.
class JapaneseDeepSeekConfig {
  const JapaneseDeepSeekConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.autoTranslate = true,
    this.grammarEnabled = true,
    this.correctAsrErrors = true,
  });

  static const String defaultBaseUrl = 'https://api.deepseek.com';
  static const String defaultModel = 'deepseek-chat';
  static const String promptVersion = 'deepseek-ja-v1';
  static const String segmentationPromptVersion = 'deepseek-ja-format-v2';

  final String baseUrl;
  final String model;
  final String apiKey;
  final bool autoTranslate;
  final bool grammarEnabled;
  final bool correctAsrErrors;

  bool get isConfigured =>
      apiKey.isNotEmpty && baseUrl.isNotEmpty && model.isNotEmpty;

  bool get canAutoTranslate => autoTranslate && isConfigured;

  String get chatCompletionsUrl => '$baseUrl/chat/completions';

  /// Accepts `https://api.deepseek.com`, a custom gateway, an optional `/v1`
  /// path, or a complete `/chat/completions` URL.
  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return defaultBaseUrl;
    if (!value.contains('://')) {
      value = 'https://$value';
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty || uri.hasQuery || uri.hasFragment) {
      throw const FormatException('DeepSeek Base URL 格式不正确');
    }
    if (uri.scheme != 'https') {
      throw const FormatException('DeepSeek Base URL 必须使用 HTTPS');
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    const suffix = '/chat/completions';
    if (path.endsWith(suffix)) {
      path = path.substring(0, path.length - suffix.length);
      while (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
    }
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    ).toString();
  }
}

class JapaneseDeepSeekSettingsException implements Exception {
  const JapaneseDeepSeekSettingsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Persists DeepSeek endpoint/model/toggles in Hive and the API key in secure
/// storage.
abstract final class JapaneseDeepSeekSettings {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _apiKeyStorageKey = 'japanese_deepseek_api_key';

  static String? _apiKeyCache;
  static bool _apiKeyLoaded = false;

  static Future<JapaneseDeepSeekConfig> load() async {
    final rawBaseUrl =
        GStorage.setting.get(
          SettingBoxKey.japaneseDeepSeekBaseUrl,
          defaultValue: JapaneseDeepSeekConfig.defaultBaseUrl,
        ) as String? ??
        JapaneseDeepSeekConfig.defaultBaseUrl;
    final rawModel =
        GStorage.setting.get(
          SettingBoxKey.japaneseDeepSeekModel,
          defaultValue: JapaneseDeepSeekConfig.defaultModel,
        ) as String? ??
        JapaneseDeepSeekConfig.defaultModel;
    return JapaneseDeepSeekConfig(
      baseUrl: rawBaseUrl.isEmpty
          ? JapaneseDeepSeekConfig.defaultBaseUrl
          : rawBaseUrl,
      model: rawModel.isEmpty ? JapaneseDeepSeekConfig.defaultModel : rawModel,
      apiKey: await _readApiKey(),
      autoTranslate:
          GStorage.setting.get(
            SettingBoxKey.japaneseDeepSeekAutoTranslate,
            defaultValue: true,
          ) as bool? ??
          true,
      grammarEnabled:
          GStorage.setting.get(
            SettingBoxKey.japaneseDeepSeekGrammar,
            defaultValue: true,
          ) as bool? ??
          true,
      correctAsrErrors:
          GStorage.setting.get(
            SettingBoxKey.japaneseDeepSeekCorrectAsr,
            defaultValue: true,
          ) as bool? ??
          true,
    );
  }

  static Future<void> save({
    required String baseUrl,
    required String model,
    String? apiKey,
    required bool autoTranslate,
    required bool grammarEnabled,
    required bool correctAsrErrors,
  }) async {
    final normalizedBaseUrl = JapaneseDeepSeekConfig.normalizeBaseUrl(baseUrl);
    final trimmedModel = model.trim();
    await GStorage.setting.putAll(<String, dynamic>{
      SettingBoxKey.japaneseDeepSeekBaseUrl: normalizedBaseUrl,
      SettingBoxKey.japaneseDeepSeekModel: trimmedModel.isEmpty
          ? JapaneseDeepSeekConfig.defaultModel
          : trimmedModel,
      SettingBoxKey.japaneseDeepSeekAutoTranslate: autoTranslate,
      SettingBoxKey.japaneseDeepSeekGrammar: grammarEnabled,
      SettingBoxKey.japaneseDeepSeekCorrectAsr: correctAsrErrors,
    });
    final key = apiKey?.trim();
    if (key != null && key.isNotEmpty) {
      try {
        await _storage.write(key: _apiKeyStorageKey, value: key);
      } catch (e) {
        throw JapaneseDeepSeekSettingsException('无法保存 DeepSeek API Key：$e');
      }
      _apiKeyCache = key;
      _apiKeyLoaded = true;
    }
  }

  static Future<bool> hasApiKey() async => (await _readApiKey()).isNotEmpty;

  static Future<void> clearApiKey() async {
    try {
      await _storage.delete(key: _apiKeyStorageKey);
    } catch (e) {
      throw JapaneseDeepSeekSettingsException('无法清除 DeepSeek API Key：$e');
    }
    _apiKeyCache = null;
    _apiKeyLoaded = true;
  }

  static Future<String> _readApiKey() async {
    if (_apiKeyLoaded) return _apiKeyCache ?? '';
    try {
      final value = await _storage.read(key: _apiKeyStorageKey);
      _apiKeyCache = value;
      _apiKeyLoaded = true;
      return value ?? '';
    } catch (e) {
      throw JapaneseDeepSeekSettingsException('无法读取 DeepSeek API Key：$e');
    }
  }
}
