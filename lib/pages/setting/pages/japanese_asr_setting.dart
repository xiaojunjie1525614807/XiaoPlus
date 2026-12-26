import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Settings for the Alibaba Cloud Bailian Qwen ASR fallback.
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

  bool _loading = true;
  bool _saving = false;
  bool _hasApiKey = false;
  bool _showApiKey = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _baseUrlCtr.dispose();
    _modelCtr.dispose();
    _apiKeyCtr.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final config = await JapaneseAsrSettings.load();
      if (!mounted) return;
      setState(() {
        _baseUrlCtr.text = config.baseUrl;
        _modelCtr.text = config.model;
        _hasApiKey = config.apiKey.isNotEmpty;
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
    if (apiKey.isEmpty && !_hasApiKey) {
      SmartDialog.showToast('请填写 API Key');
      return;
    }
    setState(() => _saving = true);
    try {
      await JapaneseAsrSettings.save(
        baseUrl: _baseUrlCtr.text,
        model: _modelCtr.text,
        apiKey: apiKey.isEmpty ? null : apiKey,
      );
      final config = await JapaneseAsrSettings.load();
      if (!mounted) return;
      setState(() {
        _baseUrlCtr.text = config.baseUrl;
        _modelCtr.text = config.model;
        _apiKeyCtr.clear();
        _hasApiKey = config.apiKey.isNotEmpty;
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
      content: const Text('清除后，未缓存的视频将不能继续使用 AI 语音识别。'),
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

  Future<void> _clearCache() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('清除 AI 识别缓存'),
      content: const Text('下次打开视频时会重新调用百炼进行识别。'),
    );
    if (!confirmed || !mounted) return;
    try {
      final count = await JapaneseAsrCache.clearAll();
      if (mounted) {
        SmartDialog.showToast(count == 0 ? '没有缓存' : '已清除 $count 个缓存');
      }
    } catch (e) {
      if (mounted) SmartDialog.showToast(e.toString());
    }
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
                          '识别结果只用于日语学习面板，不负责翻译。',
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          controller: _apiKeyCtr,
                          obscureText: !_showApiKey,
                          enableSuggestions: false,
                          autocorrect: false,
                          keyboardType: TextInputType.visiblePassword,
                          decoration: InputDecoration(
                            labelText: 'API Key',
                            hintText: _hasApiKey
                                ? '已保存，留空保持不变'
                                : '填写百炼 API Key',
                            helperText: '保存在系统安全存储，不随设置导出',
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
                          '获取步骤',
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
                          '• 只在没有日语字幕时由你手动触发，不会自动识别。\n'
                          '• 只提取音频并发送到阿里云百炼，不发送 B 站 Cookie。\n'
                          '• 按音频时长计费；Qwen3-ASR-Flash 目前约 ¥0.00022/秒，以控制台为准。\n'
                          '• 只适合日语原声；中文音频不会转成日语。\n'
                          '• 识别结果可能有错字、漏词，会产生缓存避免重复计费。',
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
                          child: const Text('清除 AI 识别缓存'),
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
