import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'components/animations.dart';
import 'settings_manager.dart';

/// 设置内容体（可嵌入任意容器）
///
/// 包含外观、下载、代理三个设置分组。
/// 统一使用 Material 行控件（ListTile / SwitchListTile），标签左对齐，控件右对齐。
class SettingsBody extends StatefulWidget {
  const SettingsBody({super.key});

  @override
  State<SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<SettingsBody> {
  final SettingsManager _settings = SettingsManager.instance;

  late TextEditingController _proxyHostController;
  late TextEditingController _proxyPortController;
  late TextEditingController _proxyUsernameController;
  late TextEditingController _proxyPasswordController;

  // 下载路径显示（桌面端 + Android）
  String _downloadPathDisplay = '';

  @override
  void initState() {
    super.initState();
    _initControllers();
    _loadDownloadPathDisplay();
  }

  void _initControllers() {
    _proxyHostController = TextEditingController(text: _settings.proxyHost);
    _proxyPortController = TextEditingController(
      text: _settings.proxyPort > 0 ? _settings.proxyPort.toString() : '',
    );
    _proxyUsernameController = TextEditingController(
      text: _settings.proxyUsername,
    );
    _proxyPasswordController = TextEditingController(
      text: _settings.proxyPassword,
    );
  }

  /// 加载下载路径展示文本。
  ///
  /// 若用户未配置下载路径，则调用 [resolveDownloadPath] 解析默认可写目录。
  /// iOS 平台是否展示由 [_buildBody] 控制，此处不做平台判断。
  Future<void> _loadDownloadPathDisplay() async {
    if (!mounted) return;
    String path = _settings.downloadPath;
    if (path.isEmpty) {
      try {
        path = await _settings.resolveDownloadPath();
      } catch (_) {
        path = '';
      }
    }
    if (mounted) setState(() => _downloadPathDisplay = path);
  }

  @override
  void dispose() {
    _proxyHostController.dispose();
    _proxyPortController.dispose();
    _proxyUsernameController.dispose();
    _proxyPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, child) {
        return Container(
          color: Theme.of(context).colorScheme.surface,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              FadeSlideIn(
                delayMs: 0,
                offset: 12,
                child: _buildAppearanceSection(),
              ),
              FadeSlideIn(
                delayMs: 80,
                offset: 12,
                child: _buildDownloadSection(),
              ),
              FadeSlideIn(
                delayMs: 160,
                offset: 12,
                child: _buildProxySection(),
              ),
            ],
          ),
        );
      },
    );
  }

  // ========== 外观 ==========

  Widget _buildAppearanceSection() {
    return _SectionCard(
      title: '外观',
      children: [
        ListTile(title: const Text('主题风格'), trailing: _buildThemeTrailing()),
      ],
    );
  }

  Widget _buildThemeTrailing() {
    return SegmentedButton<AppThemeMode>(
      segments: const [
        ButtonSegment(value: AppThemeMode.system, label: Text('系统')),
        ButtonSegment(value: AppThemeMode.light, label: Text('浅色')),
        ButtonSegment(value: AppThemeMode.dark, label: Text('深色')),
      ],
      selected: {_settings.themeMode},
      onSelectionChanged: (values) =>
          setState(() => _settings.themeMode = values.first),
    );
  }

  // ========== 下载设置 ==========

  Widget _buildDownloadSection() {
    final children = <Widget>[
      // 同时下载数
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('同时下载数'),
                Text('${_settings.maxConcurrentDownloads} 个任务'),
              ],
            ),
            Slider(
              value: _settings.maxConcurrentDownloads.toDouble(),
              min: 1,
              max: 10,
              divisions: 9,
              label: '${_settings.maxConcurrentDownloads}',
              onChanged: (v) =>
                  setState(() => _settings.maxConcurrentDownloads = v.round()),
            ),
          ],
        ),
      ),
    ];

    if (_settings.isMobile) {
      // 移动网络下载开关
      children.add(
        SwitchListTile(
          title: const Text('移动网络下载'),
          value: _settings.mobileNetworkEnabled ?? false,
          onChanged: (v) => setState(() => _settings.mobileNetworkEnabled = v),
        ),
      );
    }

    // iOS 沙盒限制隐藏路径配置；其他所有平台（Android/macOS/Windows/Linux）显示
    if (!Platform.isIOS) {
      children.add(_buildDownloadPathTile());
    }

    return _SectionCard(title: '下载设置', children: children);
  }

  /// 通用下载路径行（桌面端 + Android，点击选择目录）
  Widget _buildDownloadPathTile() {
    final valueText = _downloadPathDisplay;
    final isPlaceholder = valueText.isEmpty;
    return ListTile(
      title: const Text('下载路径'),
      subtitle: Text(
        isPlaceholder ? '点击选择目录' : valueText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: isPlaceholder
              ? Theme.of(context).colorScheme.onSurfaceVariant
              : null,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      onTap: _pickFolder,
    );
  }

  /// 文件夹选择（桌面端 + Android 统一入口）
  ///
  /// 桌面端由用户通过 file_selector 显式选择目录，获得持久访问授权；
  /// Android 默认路径为应用外部私有目录，无需运行时权限。
  Future<void> _pickFolder() async {
    final path = await getDirectoryPath();
    if (path != null && path.isNotEmpty && mounted) {
      setState(() {
        _settings.downloadPath = path;
        _downloadPathDisplay = path;
      });
    }
  }

  // ========== 代理 ==========

  Widget _buildProxySection() {
    final rows = <Widget>[
      // 代理开关
      SwitchListTile(
        title: const Text('代理'),
        value: _settings.proxyEnabled,
        onChanged: (v) => setState(() => _settings.proxyEnabled = v),
      ),
    ];

    if (_settings.proxyEnabled) {
      rows.addAll([
        _buildProxyFieldTile(
          label: '服务器',
          controller: _proxyHostController,
          hint: '代理服务器地址',
          onChanged: (value) => _settings.proxyHost = value,
        ),
        _buildProxyFieldTile(
          label: '端口',
          controller: _proxyPortController,
          hint: '1-65535',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (value) {
            final port = int.tryParse(value) ?? 0;
            _settings.proxyPort = port.clamp(0, 65535);
          },
        ),
        // 认证开关
        SwitchListTile(
          title: const Text('认证'),
          value: _settings.proxyAuthEnabled,
          onChanged: (v) => setState(() => _settings.proxyAuthEnabled = v),
        ),
      ]);

      if (_settings.proxyAuthEnabled) {
        rows.addAll([
          _buildProxyFieldTile(
            label: '用户名',
            controller: _proxyUsernameController,
            hint: '代理认证用户名',
            onChanged: (value) => _settings.proxyUsername = value,
          ),
          _buildProxyFieldTile(
            label: '密码',
            controller: _proxyPasswordController,
            hint: '代理认证密码',
            obscureText: true,
            onChanged: (value) => _settings.proxyPassword = value,
          ),
        ]);
      }
    }
    return _SectionCard(title: '代理设置', children: rows);
  }

  /// 代理文本输入行（ListTile + 右侧限宽 TextField）。
  Widget _buildProxyFieldTile({
    required String label,
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    bool obscureText = false,
  }) {
    return ListTile(
      title: Text(label),
      trailing: SizedBox(
        width: 200,
        child: TextField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          obscureText: obscureText,
          textAlign: TextAlign.right,
          decoration: InputDecoration(
            hintText: hint,
            border: InputBorder.none,
            isDense: true,
          ),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// 分组卡片
///
/// 背景为 secondarySystemGroupedBackground，卡片为 systemGroupedBackground，
/// 与 iOS Settings 默认配色相反。卡片内使用简单全宽分割线分隔行。
class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(children: _insertDividers(context, children)),
          ),
        ],
      ),
    );
  }

  List<Widget> _insertDividers(BuildContext context, List<Widget> children) {
    if (children.length <= 1) return children;
    final result = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      result.add(children[i]);
      if (i < children.length - 1) {
        result.add(const Divider(height: 0.5, thickness: 0.5));
      }
    }
    return result;
  }
}

/// 设置页面（独立导航时使用）
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: const SafeArea(child: SettingsBody()),
    );
  }
}
