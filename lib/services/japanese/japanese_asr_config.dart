import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum JapaneseAsrEngine { auto, local, cloud }

extension JapaneseAsrEngineLabels on JapaneseAsrEngine {
  String get label => switch (this) {
    JapaneseAsrEngine.auto => '自动（本地优先）',
    JapaneseAsrEngine.local => '本地离线',
    JapaneseAsrEngine.cloud => '云端百炼',
  };
}

JapaneseAsrEngine japaneseAsrEngineFromStorage(Object? value) {
  final name = value?.toString();
  for (final engine in JapaneseAsrEngine.values) {
    if (engine.name == name) return engine;
  }
  return JapaneseAsrEngine.auto;
}

class JapaneseAsrRuntime {
  const JapaneseAsrRuntime({
    required this.engine,
    required this.localModelInstalled,
  });

  final JapaneseAsrEngine engine;
  final bool localModelInstalled;
}

/// Resolves the engine that can actually run right now.
///
/// Prefer the installed offline model in auto mode, then fall back to the
/// cloud. Returns null when the selected mode has no usable engine.
JapaneseAsrRuntime? resolveJapaneseAsrRuntime({
  required JapaneseAsrConfig config,
  required bool localModelInstalled,
}) {
  final engine = switch (config.engine) {
    JapaneseAsrEngine.auto =>
      localModelInstalled
          ? JapaneseAsrEngine.local
          : (config.isCloudConfigured ? JapaneseAsrEngine.cloud : null),
    JapaneseAsrEngine.local =>
      localModelInstalled ? JapaneseAsrEngine.local : null,
    JapaneseAsrEngine.cloud =>
      config.isCloudConfigured ? JapaneseAsrEngine.cloud : null,
  };
  if (engine == null) return null;
  return JapaneseAsrRuntime(
    engine: engine,
    localModelInstalled: localModelInstalled,
  );
}

/// Configuration for the Japanese ASR engine (local or cloud).
class JapaneseAsrConfig {
  const JapaneseAsrConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.engine = JapaneseAsrEngine.auto,
  });

  static const String defaultModel = 'qwen3-asr-flash';

  /// OpenAI-compatible base URL ending with `/compatible-mode/v1`.
  final String baseUrl;
  final String model;
  final String apiKey;
  final JapaneseAsrEngine engine;

  bool get isCloudConfigured =>
      apiKey.isNotEmpty && baseUrl.isNotEmpty && model.isNotEmpty;

  bool get isConfigured => isCloudConfigured;

  String get chatCompletionsUrl => '$baseUrl/chat/completions';

  /// Accepts either the API Host copied from the Bailian console or a full
  /// compatible-mode Base URL. The returned URL always ends in
  /// `/compatible-mode/v1`.
  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return '';
    if (!value.contains('://')) {
      value = 'https://$value';
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty || uri.hasQuery || uri.hasFragment) {
      throw const FormatException('API Host 格式不正确');
    }
    if (uri.scheme != 'https') {
      throw const FormatException('API Host 必须使用 HTTPS');
    }

    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    const completionsSuffix = '/chat/completions';
    if (path.endsWith(completionsSuffix)) {
      path = path.substring(0, path.length - completionsSuffix.length);
      while (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
    }
    const compatibleSuffix = '/compatible-mode/v1';
    if (!path.endsWith(compatibleSuffix)) {
      path = '$path$compatibleSuffix';
    }
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    ).toString();
  }
}

class JapaneseAsrSettingsException implements Exception {
  const JapaneseAsrSettingsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Persists the non-secret ASR settings in Hive and the API key in the
/// platform's secure storage (Android Keystore on Android).
abstract final class JapaneseAsrSettings {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _apiKeyStorageKey = 'japanese_asr_api_key';

  static String? _apiKeyCache;
  static bool _apiKeyLoaded = false;

  static Future<JapaneseAsrConfig> load() async {
    final baseUrl =
        GStorage.setting.get(
          SettingBoxKey.japaneseAsrBaseUrl,
          defaultValue: '',
        ) as String? ??
        '';
    final model =
        GStorage.setting.get(
          SettingBoxKey.japaneseAsrModel,
          defaultValue: JapaneseAsrConfig.defaultModel,
        ) as String? ??
        JapaneseAsrConfig.defaultModel;
    final engine = japaneseAsrEngineFromStorage(
      GStorage.setting.get(SettingBoxKey.japaneseAsrEngine),
    );
    return JapaneseAsrConfig(
      baseUrl: baseUrl,
      model: model.isEmpty ? JapaneseAsrConfig.defaultModel : model,
      apiKey: await _readApiKey(),
      engine: engine,
    );
  }

  static Future<void> save({
    required String baseUrl,
    required String model,
    String? apiKey,
    JapaneseAsrEngine? engine,
  }) async {
    final normalizedBaseUrl = baseUrl.trim().isEmpty
        ? ''
        : JapaneseAsrConfig.normalizeBaseUrl(baseUrl);
    final trimmedModel = model.trim();
    await GStorage.setting.putAll(<String, dynamic>{
      SettingBoxKey.japaneseAsrBaseUrl: normalizedBaseUrl,
      SettingBoxKey.japaneseAsrModel: trimmedModel.isEmpty
          ? JapaneseAsrConfig.defaultModel
          : trimmedModel,
      SettingBoxKey.japaneseAsrEngine: (engine ?? JapaneseAsrEngine.auto).name,
    });
    final key = apiKey?.trim();
    if (key != null && key.isNotEmpty) {
      try {
        await _storage.write(key: _apiKeyStorageKey, value: key);
      } catch (e) {
        throw JapaneseAsrSettingsException('无法保存 API Key：$e');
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
      throw JapaneseAsrSettingsException('无法清除 API Key：$e');
    }
    _apiKeyCache = null;
    _apiKeyLoaded = true;
  }

  static Future<void> clearAll() async {
    await clearApiKey();
    await GStorage.setting.putAll(<String, dynamic>{
      SettingBoxKey.japaneseAsrBaseUrl: '',
      SettingBoxKey.japaneseAsrModel: JapaneseAsrConfig.defaultModel,
      SettingBoxKey.japaneseAsrEngine: JapaneseAsrEngine.auto.name,
    });
  }

  static Future<String> _readApiKey() async {
    if (_apiKeyLoaded) return _apiKeyCache ?? '';
    try {
      final value = await _storage.read(key: _apiKeyStorageKey);
      _apiKeyCache = value;
      _apiKeyLoaded = true;
      return value ?? '';
    } catch (e) {
      throw JapaneseAsrSettingsException('无法读取 API Key：$e');
    }
  }
}
