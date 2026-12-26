import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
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
    this.localModel,
    required this.cacheVariant,
  });

  final JapaneseAsrEngine engine;
  final JapaneseLocalAsrModel? localModel;
  final String cacheVariant;
}

/// Resolves the engine that can actually run right now.
///
/// Auto mode prefers the selected local model, then another installed local
/// model, then the cloud. Local mode only uses the selected model. Returns
/// null when the selected mode has no usable engine.
JapaneseAsrRuntime? resolveJapaneseAsrRuntime({
  required JapaneseAsrConfig config,
  required JapaneseLocalAsrModel selectedLocalModel,
  required bool selectedLocalModelInstalled,
  JapaneseLocalAsrModel? fallbackLocalModel,
}) {
  JapaneseAsrRuntime localRuntime(JapaneseLocalAsrModel model) =>
      JapaneseAsrRuntime(
        engine: JapaneseAsrEngine.local,
        localModel: model,
        cacheVariant: model.id == JapaneseLocalAsrModel.moonshine.id
            ? ''
            : 'local-${model.id}',
      );
  JapaneseAsrRuntime cloudRuntime() => JapaneseAsrRuntime(
    engine: JapaneseAsrEngine.cloud,
    cacheVariant: 'cloud-${config.model}',
  );

  switch (config.engine) {
    case JapaneseAsrEngine.auto:
      if (selectedLocalModelInstalled) return localRuntime(selectedLocalModel);
      if (fallbackLocalModel != null) return localRuntime(fallbackLocalModel);
      return config.isCloudConfigured ? cloudRuntime() : null;
    case JapaneseAsrEngine.local:
      return selectedLocalModelInstalled
          ? localRuntime(selectedLocalModel)
          : null;
    case JapaneseAsrEngine.cloud:
      return config.isCloudConfigured ? cloudRuntime() : null;
  }
}

/// Resolves the runtime using the local models actually installed on device.
Future<JapaneseAsrRuntime?> resolveJapaneseAsrRuntimeFromDevice(
  JapaneseAsrConfig config,
) async {
  final selected = JapaneseLocalAsrModel.byId(config.localModelId);
  final selectedInstalled = await selected.isInstalled();
  JapaneseLocalAsrModel? fallback;
  if (!selectedInstalled && config.engine == JapaneseAsrEngine.auto) {
    for (final model in JapaneseLocalAsrModel.values) {
      if (model.id == selected.id) continue;
      if (await model.isInstalled()) {
        fallback = model;
        break;
      }
    }
  }
  return resolveJapaneseAsrRuntime(
    config: config,
    selectedLocalModel: selected,
    selectedLocalModelInstalled: selectedInstalled,
    fallbackLocalModel: fallback,
  );
}

/// Configuration for the Japanese ASR engine (local or cloud).
class JapaneseAsrConfig {
  const JapaneseAsrConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.engine = JapaneseAsrEngine.auto,
    this.localModelId = JapaneseLocalAsrModel.defaultId,
  });

  static const String defaultModel = 'qwen3-asr-flash';

  /// OpenAI-compatible base URL ending with `/compatible-mode/v1`.
  final String baseUrl;
  final String model;
  final String apiKey;
  final JapaneseAsrEngine engine;
  final String localModelId;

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
    final localModelId =
        GStorage.setting.get(
          SettingBoxKey.japaneseAsrLocalModel,
          defaultValue: JapaneseLocalAsrModel.defaultId,
        ) as String? ??
        JapaneseLocalAsrModel.defaultId;
    return JapaneseAsrConfig(
      baseUrl: baseUrl,
      model: model.isEmpty ? JapaneseAsrConfig.defaultModel : model,
      apiKey: await _readApiKey(),
      engine: engine,
      localModelId: JapaneseLocalAsrModel.byId(localModelId).id,
    );
  }

  static Future<void> save({
    required String baseUrl,
    required String model,
    String? apiKey,
    JapaneseAsrEngine? engine,
    String? localModelId,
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
      SettingBoxKey.japaneseAsrLocalModel: JapaneseLocalAsrModel.byId(
        localModelId,
      ).id,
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
      SettingBoxKey.japaneseAsrLocalModel: JapaneseLocalAsrModel.defaultId,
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
