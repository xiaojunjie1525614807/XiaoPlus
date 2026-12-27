import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/pages/setting/pages/japanese_study_cache_page.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_common.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
import 'package:PiliPlus/services/japanese/japanese_study_ai_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_grouping_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_reading_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_segmentation_cache.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Settings for the Japanese study ASR engine and offline model.
class JapaneseAsrSettingPage extends StatefulWidget {
  const JapaneseAsrSettingPage({super.key});

  @override
  State<JapaneseAsrSettingPage> createState() => _JapaneseAsrSettingPageState();
}

class _JapaneseAsrSettingPageState extends State<JapaneseAsrSettingPage> {
  final _baseUrlCtr = TextEditingController();
  final _modelCtr = TextEditingController(
    text: JapaneseAsrConfig.defaultModel,
  );
  final _apiKeyCtr = TextEditingController();
  final _deepSeekApiKeyCtr = TextEditingController();
  final _deepSeekBaseUrlCtr = TextEditingController(
    text: JapaneseDeepSeekConfig.defaultBaseUrl,
  );
  final _deepSeekModelCtr = TextEditingController(
    text: JapaneseDeepSeekConfig.defaultModel,
  );

  bool _loading = true;
  bool _saving = false;
  bool _hasApiKey = false;
  bool _showApiKey = false;
  bool _hasDeepSeekKey = false;
  bool _showDeepSeekKey = false;
  bool _deepSeekAutoTranslate = true;
  bool _deepSeekGrammar = true;
  JapaneseAsrEngine _engine = JapaneseAsrEngine.auto;
  String _localModelId = JapaneseLocalAsrModel.defaultId;
  final Set<String> _installedModelIds = {};

  String? _downloadingModelId;
  int _downloadReceived = 0;
  int _downloadTotal = 0;
  String _downloadFile = '';
  CancelToken? _downloadCancelToken;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    if (_downloadCancelToken != null) {
      _downloadCancelToken!.cancel('page disposed');
      _downloadCancelToken = null;
    }
    _baseUrlCtr.dispose();
    _modelCtr.dispose();
    _apiKeyCtr.dispose();
    _deepSeekApiKeyCtr.dispose();
    _deepSeekBaseUrlCtr.dispose();
    _deepSeekModelCtr.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final config = await JapaneseAsrSettings.load();
      final installed = await _loadInstalledModelIds();
      final deepSeekConfig = await JapaneseDeepSeekSettings.load();
      if (!mounted) return;
      setState(() {
        _baseUrlCtr.text = config.baseUrl;
        _modelCtr.text = config.model;
        _hasApiKey = config.apiKey.isNotEmpty;
        _engine = config.engine;
        _localModelId = config.localModelId;
        _installedModelIds
          ..clear()
          ..addAll(installed);
        _deepSeekBaseUrlCtr.text = deepSeekConfig.baseUrl;
        _deepSeekModelCtr.text = deepSeekConfig.model;
        _hasDeepSeekKey = deepSeekConfig.apiKey.isNotEmpty;
        _deepSeekAutoTranslate = deepSeekConfig.autoTranslate;
        _deepSeekGrammar = deepSeekConfig.grammarEnabled;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      SmartDialog.showToast(e.toString());
    }
  }

  Future<Set<String>> _loadInstalledModelIds() async {
    final installed = <String>{};
    for (final model in JapaneseLocalAsrModel.values) {
      if (await model.isInstalled()) installed.add(model.id);
    }
    return installed;
  }

  Future<void> _save() async {
    if (_saving) return;
    final apiKey = _apiKeyCtr.text.trim();
    if (_engine == JapaneseAsrEngine.cloud) {
      if (_baseUrlCtr.text.trim().isEmpty) {
        SmartDialog.showToast('请填写 API Host');
        return;
      }
      if (apiKey.isEmpty && !_hasApiKey) {
        SmartDialog.showToast('请填写 API Key');
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await JapaneseAsrSettings.save(
        baseUrl: _baseUrlCtr.text,
        model: _modelCtr.text,
        apiKey: apiKey.isEmpty ? null : apiKey,
        engine: _engine,
        localModelId: _localModelId,
      );
      await JapaneseDeepSeekSettings.save(
        baseUrl: _deepSeekBaseUrlCtr.text,
        model: _deepSeekModelCtr.text,
        apiKey: _deepSeekApiKeyCtr.text.trim().isEmpty
            ? null
            : _deepSeekApiKeyCtr.text,
        autoTranslate: _deepSeekAutoTranslate,
        grammarEnabled: _deepSeekGrammar,
      );
      final config = await JapaneseAsrSettings.load();
      final installed = await _loadInstalledModelIds();
      final deepSeekConfig = await JapaneseDeepSeekSettings.load();
      if (!mounted) return;
      setState(() {
        _baseUrlCtr.text = config.baseUrl;
        _modelCtr.text = config.model;
        _apiKeyCtr.clear();
        _hasApiKey = config.apiKey.isNotEmpty;
        _engine = config.engine;
        _localModelId = config.localModelId;
        _installedModelIds
          ..clear()
          ..addAll(installed);
        _deepSeekBaseUrlCtr.text = deepSeekConfig.baseUrl;
        _deepSeekModelCtr.text = deepSeekConfig.model;
        _deepSeekApiKeyCtr.clear();
        _hasDeepSeekKey = deepSeekConfig.apiKey.isNotEmpty;
        _deepSeekAutoTranslate = deepSeekConfig.autoTranslate;
        _deepSeekGrammar = deepSeekConfig.grammarEnabled;
        _saving = false;
      });
      SmartDialog.showToast('已保存');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      SmartDialog.showToast(e.toString());
    }
  }

  Future<void> _clearApiKey() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('清除 API Key'),
      content: const Text('清除后，未缓存的视频将不能继续使用云端 AI 语音识别。'),
    );
    if (!confirmed || !mounted) return;
    try {
      await JapaneseAsrSettings.clearApiKey();
      if (!mounted) return;
      setState(() {
        _hasApiKey = false;
        _apiKeyCtr.clear();
      });
      SmartDialog.showToast('已清除 API Key');
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    }
  }

  Future<void> _clearDeepSeekKey() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('清除 DeepSeek API Key'),
      content: const Text(
        '清除后，无中文字幕的视频将无法按语法句整理、自动翻译、选择上下文读音和建议汉字，也无法生成语法讲解。',
      ),
    );
    if (!confirmed || !mounted) return;
    try {
      await JapaneseDeepSeekSettings.clearApiKey();
      if (!mounted) return;
      setState(() {
        _hasDeepSeekKey = false;
        _deepSeekApiKeyCtr.clear();
      });
      SmartDialog.showToast('已清除 DeepSeek API Key');
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    }
  }

  Future<void> _clearCache() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('清除 AI 识别/分句/翻译/读音缓存'),
      content: const Text(
        '下次打开视频时会重新进行 AI 识别、语法分句、自动翻译和上下文读音/汉字分析。',
      ),
    );
    if (!confirmed || !mounted) return;
    try {
      final count =
          await JapaneseAsrCache.clearAll() +
          await JapaneseStudyAiCache.clearAll() +
          await JapaneseStudyGroupingCache.clearAll() +
          await JapaneseStudyReadingCache.clearAll() +
          await JapaneseStudySegmentationCache.clearAll();
      if (mounted) {
        SmartDialog.showToast(count == 0 ? '没有缓存' : '已清除 $count 个缓存');
      }
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    }
  }

  Future<void> _downloadModel(JapaneseLocalAsrModel model) async {
    if (_downloadingModelId != null) return;
    final cancelToken = CancelToken();
    setState(() {
      _downloadingModelId = model.id;
      _downloadCancelToken = cancelToken;
      _downloadReceived = 0;
      _downloadTotal = model.expectedBytes;
      _downloadFile = model.files.first.name;
    });
    try {
      await model.download(
        cancelToken: cancelToken,
        onProgress: (received, total, file) {
          if (!mounted) return;
          setState(() {
            _downloadReceived = received;
            _downloadTotal = total;
            _downloadFile = file;
          });
        },
      );
      final installed = await model.isInstalled();
      if (!mounted) return;
      setState(() {
        if (installed) {
          _installedModelIds.add(model.id);
          _localModelId = model.id;
        }
      });
      SmartDialog.showToast('${model.shortName} 已下载，已设为当前本地模型；请点击保存');
    } on JapaneseLocalAsrCancelled {
      if (mounted) SmartDialog.showToast('已取消下载');
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _downloadingModelId = null;
          _downloadCancelToken = null;
        });
      } else {
        _downloadCancelToken = null;
      }
    }
  }

  void _cancelDownload() {
    _downloadCancelToken?.cancel('cancelled');
  }

  Future<void> _deleteModel(JapaneseLocalAsrModel model) async {
    if (_downloadingModelId != null) return;
    final confirmed = await showConfirmDialog(
      context: context,
      title: Text('删除 ${model.shortName}'),
      content: Text(
        '删除后将无法使用该本地模型；重新下载需要约 '
        '${_formatSize(model.expectedBytes)} 流量。\n\n'
        'AI 识别缓存不会删除。',
      ),
    );
    if (!confirmed || !mounted) return;
    try {
      await model.delete();
      if (!mounted) return;
      setState(() {
        _installedModelIds.remove(model.id);
        if (_localModelId == model.id) {
          final remaining = JapaneseLocalAsrModel.values.where(
            (candidate) =>
                candidate.id != model.id &&
                _installedModelIds.contains(candidate.id),
          );
          if (remaining.isNotEmpty) {
            _localModelId = remaining.first.id;
          }
        }
      });
      SmartDialog.showToast('已删除 ${model.shortName}');
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    }
  }

  String _modelStatusText(JapaneseLocalAsrModel model) {
    if (_downloadingModelId == model.id) {
      final percent = _downloadTotal > 0
          ? (_downloadReceived * 100 / _downloadTotal).clamp(0, 100)
          : 0;
      return '${percent.toStringAsFixed(0)}%';
    }
    if (_installedModelIds.contains(model.id)) return '已下载，可离线使用';
    return '未下载';
  }

  String _formatSize(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  String _formatShortSize(int bytes) => '${(bytes / (1024 * 1024)).round()} MB';

  Widget _buildLocalModelCard(
    JapaneseLocalAsrModel model,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final installed = _installedModelIds.contains(model.id);
    final downloading = _downloadingModelId == model.id;
    final anyDownloading = _downloadingModelId != null;
    final selected = _localModelId == model.id;
    final statusColor = installed ? scheme.primary : scheme.outline;
    final status = _modelStatusText(model);
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RadioListTile<String>(
            value: model.id,
            contentPadding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
            title: Row(
              children: [
                Icon(
                  model.isFast ? Icons.speed_rounded : Icons.auto_awesome,
                  size: 18,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${model.displayName} · ${model.version}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(left: 24, top: 2),
              child: Text(
                model.summary,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      installed
                          ? Icons.offline_bolt_outlined
                          : Icons.cloud_download_outlined,
                      size: 16,
                      color: statusColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      status,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 12,
                        fontWeight: installed || downloading
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                if (downloading) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: _downloadTotal > 0
                        ? (_downloadReceived / _downloadTotal)
                              .clamp(0.0, 1.0)
                              .toDouble()
                        : null,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '正在下载 $_downloadFile · '
                    '${_formatSize(_downloadReceived)} / '
                    '${_formatSize(_downloadTotal)}',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _cancelDownload,
                    icon: const Icon(Icons.close),
                    label: const Text('取消下载'),
                  ),
                ] else if (installed) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: anyDownloading
                            ? null
                            : () => _deleteModel(model),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('删除'),
                      ),
                    ],
                  ),
                ] else ...[
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: anyDownloading
                        ? null
                        : () => _downloadModel(model),
                    icon: const Icon(Icons.download),
                    label: Text(
                      '下载（约 ${_formatShortSize(model.expectedBytes)}）',
                    ),
                  ),
                ],
                TextButton.icon(
                  onPressed: () async {
                    await PageUtils.launchURL(model.modelCardUrl);
                  },
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('模型来源与许可'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasLegacyHaas =
        _installedModelIds.contains(JapaneseLocalAsrModel.haasV1.id) ||
        _localModelId == JapaneseLocalAsrModel.haasV1.id;
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('日语学习 AI 识别'),
        actions: [
          TextButton(
            onPressed: _saving || _loading ? null : _save,
            child: const Text('保存'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ViewInsetsSafeArea(
              child: CustomScrollView(
                slivers: [
                  ViewSliverSafeArea.only(
                    minTop: 20,
                    minLeft: 20,
                    minRight: 20,
                    minBottom: 24,
                    bottom: true,
                    sliver: SliverList.list(
                      children: [
                        Text(
                          '为没有日语字幕的日语原声视频提供 AI 字幕。'
                          '本地识别不上传音频；云端模式只把音频发给阿里云百炼；'
                          '没有中文字幕时，DeepSeek 只接收日语文本用于按语法句整理、翻译、选择上下文读音/建议汉字和语法讲解。',
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          '识别方式',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Card(
                          margin: EdgeInsets.zero,
                          child: RadioGroup<JapaneseAsrEngine>(
                            groupValue: _engine,
                            onChanged: (value) {
                              if (value == null) return;
                              setState(() => _engine = value);
                            },
                            child: Column(
                              children: [
                                RadioListTile<JapaneseAsrEngine>(
                                  value: JapaneseAsrEngine.auto,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(JapaneseAsrEngine.auto.label),
                                  subtitle: const Text(
                                    '优先使用已安装的本地模型，否则使用云端',
                                  ),
                                ),
                                RadioListTile<JapaneseAsrEngine>(
                                  value: JapaneseAsrEngine.local,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(JapaneseAsrEngine.local.label),
                                  subtitle: const Text(
                                    '只使用下方选中的本地模型；不联网',
                                  ),
                                ),
                                RadioListTile<JapaneseAsrEngine>(
                                  value: JapaneseAsrEngine.cloud,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(JapaneseAsrEngine.cloud.label),
                                  subtitle: const Text('需要百炼 API；音频会上传'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          '本地离线模型',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '自动模式优先使用已安装的模型；本地离线模式只使用选中的模型。'
                          'Moonshine 最轻，Kanaria 快速且更准，'
                          'Haas-ja v1.5 精度最高，但更大、更慢、更占内存。',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        RadioGroup<String>(
                          groupValue: _localModelId,
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() => _localModelId = value);
                          },
                          child: Column(
                            children: [
                              _buildLocalModelCard(
                                JapaneseLocalAsrModel.moonshine,
                                scheme,
                                textTheme,
                              ),
                              const SizedBox(height: 10),
                              _buildLocalModelCard(
                                JapaneseLocalAsrModel.kanaria,
                                scheme,
                                textTheme,
                              ),
                              const SizedBox(height: 10),
                              _buildLocalModelCard(
                                JapaneseLocalAsrModel.haasV15,
                                scheme,
                                textTheme,
                              ),
                              if (hasLegacyHaas) ...[
                                const SizedBox(height: 10),
                                _buildLocalModelCard(
                                  JapaneseLocalAsrModel.haasV1,
                                  scheme,
                                  textTheme,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '下载中断后，已完成的文件会保留。Kanaria 约 274 MB，'
                          'Haas-ja v1.5 约 866 MB，建议连接 Wi-Fi 并保持此页面打开。'
                          'Haas-ja v1.5 使用社区 ONNX 转换版。'
                          '${hasLegacyHaas ? '旧版 Haas-ja v1.0 已不再推荐，可删除释放空间。' : ''}',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          '语法分句、翻译、读音与汉字建议（DeepSeek）',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '有中文字幕时直接使用字幕，不调用 DeepSeek；没有中文字幕时，'
                          '自动把日语原文和分词结果发给 DeepSeek，按语法把相邻片段整理成完整句子，'
                          '再翻译、讲解，并按上下文选择读音、建议汉字。只发送文本，不发送音频。',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  controller: _deepSeekApiKeyCtr,
                                  obscureText: !_showDeepSeekKey,
                                  enableSuggestions: false,
                                  autocorrect: false,
                                  keyboardType: TextInputType.visiblePassword,
                                  decoration: InputDecoration(
                                    labelText: 'DeepSeek API Key',
                                    hintText: _hasDeepSeekKey
                                        ? '已保存，留空保持不变'
                                        : '填写 DeepSeek API Key',
                                    helperText: '保存在系统安全存储；不会随设置导出',
                                    border: const OutlineInputBorder(),
                                    suffixIcon: IconButton(
                                      tooltip: _showDeepSeekKey ? '隐藏' : '显示',
                                      onPressed: () => setState(
                                        () => _showDeepSeekKey =
                                            !_showDeepSeekKey,
                                      ),
                                      icon: Icon(
                                        _showDeepSeekKey
                                            ? Icons.visibility_off
                                            : Icons.visibility,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                TextField(
                                  controller: _deepSeekBaseUrlCtr,
                                  keyboardType: TextInputType.url,
                                  autocorrect: false,
                                  decoration: const InputDecoration(
                                    labelText: 'DeepSeek Base URL',
                                    helperText:
                                        '默认 https://api.deepseek.com；支持自定义网关',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                TextField(
                                  controller: _deepSeekModelCtr,
                                  autocorrect: false,
                                  decoration: const InputDecoration(
                                    labelText: 'DeepSeek 模型',
                                    helperText: '默认 deepseek-chat',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('启用 DeepSeek 翻译与读音分析'),
                                  subtitle: const Text(
                                    '无中文字幕时，识别或日语字幕原文会发送给 DeepSeek '
                                    '整理语法句、翻译，并按上下文选择读音、建议汉字',
                                  ),
                                  value: _deepSeekAutoTranslate,
                                  onChanged: (value) => setState(
                                    () => _deepSeekAutoTranslate = value,
                                  ),
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('生成语法讲解'),
                                  subtitle: const Text('随翻译一起返回简短语法说明'),
                                  value: _deepSeekGrammar,
                                  onChanged: _deepSeekAutoTranslate
                                      ? (value) => setState(
                                          () => _deepSeekGrammar = value,
                                        )
                                      : null,
                                ),
                                TextButton.icon(
                                  onPressed: () async {
                                    await PageUtils.launchURL(
                                      'https://platform.deepseek.com/api_keys',
                                    );
                                  },
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                  label: const Text('打开 DeepSeek API Keys 页面'),
                                ),
                                if (_hasDeepSeekKey) ...[
                                  const SizedBox(height: 2),
                                  OutlinedButton.icon(
                                    onPressed: _clearDeepSeekKey,
                                    icon: const Icon(Icons.delete_outline),
                                    label: const Text('清除 DeepSeek API Key'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          '云端识别（阿里云百炼）',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '仅在选择“云端百炼”或自动模式没有本地模型时使用。',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _apiKeyCtr,
                          obscureText: !_showApiKey,
                          enableSuggestions: false,
                          autocorrect: false,
                          keyboardType: TextInputType.visiblePassword,
                          decoration: InputDecoration(
                            labelText: '百炼 API Key',
                            hintText: _hasApiKey
                                ? '已保存，留空保持不变'
                                : '填写百炼 API Key',
                            helperText: '仅云端识别需要；保存在系统安全存储，不随设置导出',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: _showApiKey ? '隐藏' : '显示',
                              onPressed: () => setState(
                                () => _showApiKey = !_showApiKey,
                              ),
                              icon: Icon(
                                _showApiKey
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          controller: _baseUrlCtr,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'API Host / Base URL',
                            hintText:
                                'https://llm-xxxx.cn-beijing.maas.aliyuncs.com',
                            helperText: '创建 API Key 时复制 API Host；会自动补 /compatible-mode/v1',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          controller: _modelCtr,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: '模型',
                            helperText: '默认 qwen3-asr-flash',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 22),
                        FilledButton.tonalIcon(
                          onPressed: () => PageUtils.launchURL(
                            'https://bailian.console.aliyun.com/cn-beijing/model/settings/api-key',
                          ),
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('打开百炼 API Key 页面'),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          '云端获取步骤',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '1. 登录阿里云百炼控制台，进入华北 2（北京）。\n'
                          '2. 打开 API-KEY 页面，创建 API Key。\n'
                          '3. 创建成功时复制完整 API Key 和 API Host。\n'
                          '4. 回到这里填写并保存。',
                          style: textTheme.bodyMedium?.copyWith(height: 1.5),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          '使用说明',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '• 本地离线：使用手机上的 Moonshine（最轻）、Kanaria（快速）'
                          '或 Haas-ja v1.5（高精度）模型，不上传音频；'
                          'Haas-ja v1.5 更准但更大更慢，首次加载模型会慢一些。\n'
                          '• 云端：只提取音频并发送到阿里云百炼，不发送 B 站 Cookie；'
                          '按音频时长计费（Qwen3-ASR-Flash 目前约 ¥0.00022/秒，以控制台为准）。\n'
                          '• 翻译：有中文字幕时直接使用字幕，不调用 DeepSeek；'
                          '没有中文字幕且开启 DeepSeek 时，日语原文会发送到 DeepSeek '
                          '按语法句整理、翻译、按上下文选择读音、建议汉字并做语法讲解。\n'
                          '• 只在没有日语字幕时由你手动触发，不会自动识别。\n'
                          '• 只适合日语原声；中文音频不会转成日语。\n'
                          '• 识别结果可能有错字、漏词，会生成缓存避免重复识别。',
                          style: textTheme.bodyMedium?.copyWith(height: 1.5),
                        ),
                        const SizedBox(height: 22),
                        if (_hasApiKey)
                          OutlinedButton(
                            onPressed: _clearApiKey,
                            child: const Text('清除 API Key'),
                          ),
                        if (_hasApiKey) const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          onPressed: () => Get.to(
                            () => const JapaneseStudyCachePage(),
                          ),
                          icon: const Icon(Icons.fact_check_outlined),
                          label: const Text('查看 AI 识别记录'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: _clearCache,
                          child: const Text('清除 AI 识别/分句/翻译/读音缓存'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
