import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_common.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
import 'package:PiliPlus/services/japanese/japanese_study_ai_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_punctuation_cache.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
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
  bool _deepSeekCorrectAsr = true;
  JapaneseAsrEngine _engine = JapaneseAsrEngine.auto;
  bool _modelInstalled = false;

  bool _downloading = false;
  int _downloadReceived = 0;
  int _downloadTotal = JapaneseLocalAsrModel.expectedBytes;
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
      final installed = await JapaneseLocalAsrModel.isInstalled();
      final deepSeekConfig = await JapaneseDeepSeekSettings.load();
      if (!mounted) return;
      setState(() {
        _baseUrlCtr.text = config.baseUrl;
        _modelCtr.text = config.model;
        _hasApiKey = config.apiKey.isNotEmpty;
        _engine = config.engine;
        _modelInstalled = installed;
        _deepSeekBaseUrlCtr.text = deepSeekConfig.baseUrl;
        _deepSeekModelCtr.text = deepSeekConfig.model;
        _hasDeepSeekKey = deepSeekConfig.apiKey.isNotEmpty;
        _deepSeekAutoTranslate = deepSeekConfig.autoTranslate;
        _deepSeekGrammar = deepSeekConfig.grammarEnabled;
        _deepSeekCorrectAsr = deepSeekConfig.correctAsrErrors;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      SmartDialog.showToast(e.toString());
    }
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
      );
      await JapaneseDeepSeekSettings.save(
        baseUrl: _deepSeekBaseUrlCtr.text,
        model: _deepSeekModelCtr.text,
        apiKey: _deepSeekApiKeyCtr.text.trim().isEmpty
            ? null
            : _deepSeekApiKeyCtr.text,
        autoTranslate: _deepSeekAutoTranslate,
        grammarEnabled: _deepSeekGrammar,
        correctAsrErrors: _deepSeekCorrectAsr,
      );
      final config = await JapaneseAsrSettings.load();
      final installed = await JapaneseLocalAsrModel.isInstalled();
      final deepSeekConfig = await JapaneseDeepSeekSettings.load();
      if (!mounted) return;
      setState(() {
        _baseUrlCtr.text = config.baseUrl;
        _modelCtr.text = config.model;
        _apiKeyCtr.clear();
        _hasApiKey = config.apiKey.isNotEmpty;
        _engine = config.engine;
        _modelInstalled = installed;
        _deepSeekBaseUrlCtr.text = deepSeekConfig.baseUrl;
        _deepSeekModelCtr.text = deepSeekConfig.model;
        _deepSeekApiKeyCtr.clear();
        _hasDeepSeekKey = deepSeekConfig.apiKey.isNotEmpty;
        _deepSeekAutoTranslate = deepSeekConfig.autoTranslate;
        _deepSeekGrammar = deepSeekConfig.grammarEnabled;
        _deepSeekCorrectAsr = deepSeekConfig.correctAsrErrors;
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
      content: const Text('清除后，无中文字幕的视频将无法整理识别文本、自动翻译和生成语法讲解。'),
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
      title: const Text('清除 AI 识别/整理/翻译缓存'),
      content: const Text('下次打开视频时会重新进行 AI 识别、文本整理和自动翻译。'),
    );
    if (!confirmed || !mounted) return;
    try {
      final count =
          await JapaneseAsrCache.clearAll() +
          await JapaneseStudyAiCache.clearAll() +
          await JapaneseStudyPunctuationCache.clearAll();
      if (mounted) {
        SmartDialog.showToast(count == 0 ? '没有缓存' : '已清除 $count 个缓存');
      }
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    }
  }

  Future<void> _downloadModel() async {
    if (_downloading) return;
    final cancelToken = CancelToken();
    setState(() {
      _downloading = true;
      _downloadCancelToken = cancelToken;
      _downloadReceived = 0;
      _downloadTotal = JapaneseLocalAsrModel.expectedBytes;
      _downloadFile = JapaneseLocalAsrModel.files.first.name;
    });
    try {
      await JapaneseLocalAsrModel.download(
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
      final installed = await JapaneseLocalAsrModel.isInstalled();
      if (!mounted) return;
      setState(() => _modelInstalled = installed);
      SmartDialog.showToast('本地模型已下载');
    } on JapaneseLocalAsrCancelled {
      if (mounted) SmartDialog.showToast('已取消下载');
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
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

  Future<void> _deleteModel() async {
    if (_downloading) return;
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('删除本地模型'),
      content: const Text(
        '删除后将无法进行本地离线识别；重新下载需要约 135 MB 流量。\n\n'
        'AI 识别缓存不会删除。',
      ),
    );
    if (!confirmed || !mounted) return;
    try {
      await JapaneseLocalAsrModel.delete();
      if (!mounted) return;
      setState(() => _modelInstalled = false);
      SmartDialog.showToast('已删除本地模型');
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    }
  }

  String get _modelStatusText {
    if (_downloading) {
      final percent = _downloadTotal > 0
          ? (_downloadReceived * 100 / _downloadTotal).clamp(0, 100)
          : 0;
      return '${percent.toStringAsFixed(0)}%';
    }
    if (_modelInstalled) return '已下载，可离线使用';
    return '未下载';
  }

  String _formatSize(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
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
                          '没有中文字幕时，DeepSeek 只接收日语文本用于整理（补标点、纠正明显错字）、翻译和语法讲解。',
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
                                    '已下载本地模型时优先离线，否则使用云端',
                                  ),
                                ),
                                RadioListTile<JapaneseAsrEngine>(
                                  value: JapaneseAsrEngine.local,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(JapaneseAsrEngine.local.label),
                                  subtitle: const Text(
                                    '不联网，识别速度取决于手机性能',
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
                        const SizedBox(height: 8),
                        Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      _modelInstalled
                                          ? Icons.offline_bolt_outlined
                                          : Icons.cloud_download_outlined,
                                      color: _modelInstalled
                                          ? scheme.primary
                                          : scheme.outline,
                                    ),
                                    const SizedBox(width: 8),
                                    const Expanded(
                                      child: Text(
                                        '${JapaneseLocalAsrModel.displayName} · '
                                        '${JapaneseLocalAsrModel.version}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (_downloading)
                                      Text(
                                        _modelStatusText,
                                        style: TextStyle(
                                          color: scheme.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    else
                                      Text(
                                        _modelStatusText,
                                        style: TextStyle(
                                          color: _modelInstalled
                                              ? scheme.primary
                                              : scheme.outline,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '约 135 MB；下载后可完全离线识别，识别时不上传音频。'
                                  '下载中断后可继续下载已完成的文件；下载期间请保持此页面打开。',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                if (_downloading) ...[
                                  const SizedBox(height: 12),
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
                                ] else if (_modelInstalled) ...[
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    onPressed: _deleteModel,
                                    icon: const Icon(Icons.delete_outline),
                                    label: const Text('删除本地模型'),
                                  ),
                                ] else ...[
                                  const SizedBox(height: 12),
                                  FilledButton.tonalIcon(
                                    onPressed: _downloadModel,
                                    icon: const Icon(Icons.download),
                                    label: const Text('下载本地模型（约 135 MB）'),
                                  ),
                                ],
                                const SizedBox(height: 2),
                                TextButton.icon(
                                  onPressed: () async {
                                    await PageUtils.launchURL(
                                      JapaneseLocalAsrModel.modelCardUrl,
                                    );
                                  },
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                  label: const Text('模型来源与许可'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          '文本整理、翻译与语法（DeepSeek）',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '有中文字幕时直接使用字幕，不调用 DeepSeek；没有中文字幕时，'
                          '自动把日语原文发给 DeepSeek 做文本整理（补标点、纠正明显错字）、翻译和语法讲解。'
                          '只发送文本，不发送音频。',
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
                                  title: const Text('无中文字幕时自动翻译'),
                                  subtitle: const Text(
                                    '识别或日语字幕原文会发送给 DeepSeek 整理和翻译',
                                  ),
                                  value: _deepSeekAutoTranslate,
                                  onChanged: (value) => setState(
                                    () => _deepSeekAutoTranslate = value,
                                  ),
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('自动纠正识别错字'),
                                  subtitle: const Text(
                                    '按语法和上下文整理 AI 语音识别文本，修正明显的同音错字；'
                                    '会额外调用一次 DeepSeek',
                                  ),
                                  value: _deepSeekCorrectAsr,
                                  onChanged: _deepSeekAutoTranslate
                                      ? (value) => setState(
                                          () => _deepSeekCorrectAsr = value,
                                        )
                                      : null,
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
                          '• 本地离线：使用手机上的 Moonshine Base JA 模型，不上传音频；'
                          '识别速度取决于手机性能，首次加载模型会慢一些。\n'
                          '• 云端：只提取音频并发送到阿里云百炼，不发送 B 站 Cookie；'
                          '按音频时长计费（Qwen3-ASR-Flash 目前约 ¥0.00022/秒，以控制台为准）。\n'
                          '• 翻译：有中文字幕时直接使用字幕，不调用 DeepSeek；'
                          '没有中文字幕且开启自动翻译时，日语原文会发送到 DeepSeek 做文本整理、翻译和语法讲解。\n'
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
                        OutlinedButton(
                          onPressed: _clearCache,
                          child: const Text('清除 AI 识别/整理/翻译缓存'),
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
