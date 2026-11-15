import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';

import 'components/download_colors.dart';
import 'engine/engine_config.dart';
import 'settings_manager.dart';

/// Cupertino 分组设置表单，不依赖 Glass 或 Material 组件。
class SettingsBody extends StatefulWidget {
  const SettingsBody({super.key});

  @override
  State<SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<SettingsBody> {
  final SettingsManager _settings = SettingsManager.instance;
  final EngineConfig _engine = EngineConfig.instance;

  late TextEditingController _proxyHostController;
  late TextEditingController _proxyPortController;
  late TextEditingController _proxyUsernameController;
  late TextEditingController _proxyPasswordController;
  late TextEditingController _downloadLimitController;
  late TextEditingController _uploadLimitController;

  @override
  void initState() {
    super.initState();
    _initControllers();
  }

  void _initControllers() {
    _proxyHostController = TextEditingController(text: _engine.proxyHost);
    _proxyPortController = TextEditingController(text: _engine.proxyPort > 0 ? _engine.proxyPort.toString() : '');
    _proxyUsernameController = TextEditingController(text: _engine.proxyUsername);
    _proxyPasswordController = TextEditingController(text: _engine.proxyPassword);
    // 限速与分享率：0 为默认值，输入框置空以展示占位提示。
    _downloadLimitController = TextEditingController(
      text: _engine.downloadRateLimitKbps > 0 ? _engine.downloadRateLimitKbps.toString() : '',
    );
    _uploadLimitController = TextEditingController(
      text: _engine.uploadRateLimitKbps > 0 ? _engine.uploadRateLimitKbps.toString() : '',
    );
  }

  @override
  void dispose() {
    _proxyHostController.dispose();
    _proxyPortController.dispose();
    _proxyUsernameController.dispose();
    _proxyPasswordController.dispose();
    _downloadLimitController.dispose();
    _uploadLimitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_engine, _settings]),
    builder: (context, _) => ColoredBox(
      color: DownloadColors(context).panel,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  _section('外观', [
                    CupertinoListTile(
                      title: const Text('主题'),
                      additionalInfo: Text(switch (_settings.themeMode) {
                        AppThemeMode.system => '跟随系统',
                        AppThemeMode.light => '浅色',
                        AppThemeMode.dark => '深色',
                      }),
                      trailing: const CupertinoListTileChevron(),
                      onTap: _chooseTheme,
                    ),
                  ]),
                  _section('下载', [
                    CupertinoListTile(
                      title: const Text('同时下载数'),
                      additionalInfo: Text('${_engine.maxConcurrentDownloads}'),
                      trailing: const CupertinoListTileChevron(),
                      onTap: _chooseConcurrentDownloads,
                    ),
                    if (_settings.isDesktop)
                      CupertinoListTile(
                        title: const Text('下载位置'),
                        subtitle: Text(_settings.effectiveDownloadPath, maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: const CupertinoListTileChevron(),
                        onTap: _pickFolder,
                      ),
                    if (_settings.isMobile)
                      _toggle(
                        '允许移动网络下载',
                        _settings.mobileNetworkEnabled ?? false,
                        (v) => _settings.mobileNetworkEnabled = v,
                      ),
                  ], footer: '同时下载数为 1–10。'),
                  _section('传输限速', [
                    _toggle('启用限速', _engine.speedLimitEnabled, (v) => _engine.speedLimitEnabled = v),
                    if (_engine.speedLimitEnabled) ...[
                      _field(
                        '下载限速',
                        _downloadLimitController,
                        '不限速',
                        (v) => _engine.downloadRateLimitKbps = int.tryParse(v) ?? 0,
                        numeric: true,
                        unit: 'KB/s',
                      ),
                      _field(
                        '上传限速',
                        _uploadLimitController,
                        '不限速',
                        (v) => _engine.uploadRateLimitKbps = int.tryParse(v) ?? 0,
                        numeric: true,
                        unit: 'KB/s',
                      ),
                    ],
                  ], footer: '留空或填写 0 表示不限速。'),
                  _section('BT 做种', [
                    _toggle('下载完成后继续分享', _engine.seedingEnabled, (v) => _engine.seedingEnabled = v),
                    if (_engine.seedingEnabled)
                      const CupertinoListTile(title: Text('分享上限'), additionalInfo: Text('3 倍')),
                  ]),
                  _section('通知', [
                    _toggle('任务完成提示', _settings.notifyOnComplete, (v) => _settings.notifyOnComplete = v),
                  ]),
                  _section('代理', [
                    _toggle('使用代理', _engine.proxyEnabled, (v) => _engine.proxyEnabled = v),
                    if (_engine.proxyEnabled) ...[
                      _field('服务器', _proxyHostController, '服务器地址', (v) => _engine.proxyHost = v),
                      _field(
                        '端口',
                        _proxyPortController,
                        '1–65535',
                        (v) => _engine.proxyPort = (int.tryParse(v) ?? 0).clamp(0, 65535),
                        numeric: true,
                        onComplete: () {
                          final port = (int.tryParse(_proxyPortController.text) ?? 0).clamp(0, 65535);
                          _proxyPortController.text = port == 0 ? '' : '$port';
                          _engine.proxyPort = port;
                        },
                      ),
                      _toggle('需要认证', _engine.proxyAuthEnabled, (v) => _engine.proxyAuthEnabled = v),
                      if (_engine.proxyAuthEnabled) ...[
                        _field('用户名', _proxyUsernameController, '用户名', (v) => _engine.proxyUsername = v),
                        _field('密码', _proxyPasswordController, '密码', (v) => _engine.proxyPassword = v, secret: true),
                      ],
                    ],
                  ]),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _section(String title, List<Widget> children, {String? footer}) => CupertinoListSection.insetGrouped(
    header: Text(
      title,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: DownloadColors(context).secondary),
    ),
    footer: footer == null
        ? null
        : Text(footer, style: TextStyle(fontSize: 13, color: DownloadColors(context).secondary)),
    backgroundColor: DownloadColors(context).panel,
    decoration: BoxDecoration(color: DownloadColors(context).surface, borderRadius: BorderRadius.circular(14)),
    separatorColor: DownloadColors(context).separator,
    children: children,
  );

  Widget _toggle(String title, bool value, ValueChanged<bool> onChanged) => CupertinoListTile(
    title: Text(title),
    trailing: CupertinoSwitch(value: value, activeTrackColor: DownloadColors(context).action, onChanged: onChanged),
  );

  Widget _field(
    String label,
    TextEditingController controller,
    String placeholder,
    ValueChanged<String> onChanged, {
    bool numeric = false,
    bool secret = false,
    String? unit,
    VoidCallback? onComplete,
  }) => CupertinoTextFormFieldRow(
    prefix: Text(unit == null ? label : '$label（$unit）'),
    controller: controller,
    placeholder: placeholder,
    textAlign: TextAlign.right,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: !secret,
    keyboardType: numeric ? TextInputType.number : TextInputType.text,
    inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
    onChanged: onChanged,
    onEditingComplete: () {
      onComplete?.call();
      FocusScope.of(context).unfocus();
    },
  );

  Future<void> _chooseConcurrentDownloads() async {
    FocusScope.of(context).unfocus();
    var selected = _engine.maxConcurrentDownloads.clamp(1, 10);
    final controller = FixedExtentScrollController(initialItem: selected - 1);
    try {
      final result = await showCupertinoModalPopup<int>(
        context: context,
        builder: (context) => Container(
          color: DownloadColors(context).surface,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    CupertinoButton(
                      foregroundColor: DownloadColors(context).label,
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        Navigator.pop(context);
                      },
                      child: Text('取消', style: TextStyle(color: DownloadColors(context).label)),
                    ),
                    const Expanded(
                      child: Center(
                        child: Text('同时下载数', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    CupertinoButton(onPressed: () => Navigator.pop(context, selected), child: const Text('完成')),
                  ],
                ),
                SizedBox(
                  height: 216,
                  child: CupertinoPicker(
                    scrollController: controller,
                    itemExtent: MediaQuery.textScalerOf(context).scale(36),
                    onSelectedItemChanged: (index) => selected = index + 1,
                    children: [for (var count = 1; count <= 10; count++) Center(child: Text('$count'))],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (result != null && mounted) _engine.maxConcurrentDownloads = result;
    } finally {
      controller.dispose();
    }
  }

  Future<void> _chooseTheme() async {
    final mode = await showCupertinoModalPopup<AppThemeMode>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('主题'),
        actions: [
          for (final mode in AppThemeMode.values)
            CupertinoActionSheetAction(
              isDefaultAction: mode == _settings.themeMode,
              onPressed: () => Navigator.pop(context, mode),
              child: Text(switch (mode) {
                AppThemeMode.system => '跟随系统',
                AppThemeMode.light => '浅色',
                AppThemeMode.dark => '深色',
              }),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () {
            HapticFeedback.mediumImpact();
            Navigator.pop(context);
          },
          child: Text('取消', style: TextStyle(color: DownloadColors(context).label)),
        ),
      ),
    );
    if (mode != null && mounted) _settings.themeMode = mode;
  }

  Future<void> _pickFolder() async {
    try {
      final path = await getDirectoryPath();
      if (path != null && path.isNotEmpty && mounted) _settings.downloadPath = path;
    } catch (error) {
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('无法选择下载位置'),
          content: Text('$error'),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
        ),
      );
    }
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.embedded = false});

  /// 主导航已占据底部空间，嵌入时不再重复预留底部安全区。
  final bool embedded;

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: DownloadColors(context).panel,
    navigationBar: CupertinoNavigationBar(
      middle: const Text('设置'),
      backgroundColor: DownloadColors(context).panel,
      automaticBackgroundVisibility: false,
    ),
    child: SafeArea(bottom: !embedded, child: const SettingsBody()),
  );
}
