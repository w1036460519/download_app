import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'components/animations.dart';
import 'components/picker_page.dart';
import 'settings_manager.dart';

/// 设置内容体（可嵌入任意容器）
///
/// 包含外观、下载、代理三个设置分组。
/// 使用 Material Card + ListTile 构建。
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
  late TextEditingController _concurrentController;

  // 桌面端下载路径显示
  String _desktopDownloadPathDisplay = '';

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
    _concurrentController = TextEditingController(
      text: '${_settings.maxConcurrentDownloads}',
    );
  }

  /// 加载桌面端下载路径显示文本
  Future<void> _loadDownloadPathDisplay() async {
    if (_settings.isDesktop && mounted) {
      setState(() {
        _desktopDownloadPathDisplay = _settings.downloadPath.isNotEmpty
            ? _settings.downloadPath
            : _settings.effectiveDownloadPath;
      });
    }
  }

  @override
  void dispose() {
    _proxyHostController.dispose();
    _proxyPortController.dispose();
    _proxyUsernameController.dispose();
    _proxyPasswordController.dispose();
    _concurrentController.dispose();
    super.dispose();
  }

  String _themeModeLabel(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return '跟随系统';
      case AppThemeMode.light:
        return '浅色';
      case AppThemeMode.dark:
        return '深色';
    }
  }

  /// 通用选择页面导航
  void _navigateToPicker<T>({
    required String title,
    required List<T> items,
    required T value,
    required String Function(T) labelBuilder,
    required ValueChanged<T> onSelected,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PickerPage<T>(
          title: title,
          items: items,
          value: value,
          labelBuilder: labelBuilder,
          onSelected: onSelected,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, child) {
        return ListView(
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
            FadeSlideIn(delayMs: 160, offset: 12, child: _buildProxySection()),
          ],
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
    final isDesktop = _settings.isDesktop;
    if (isDesktop) {
      return SegmentedButton<AppThemeMode>(
        segments: const [
          ButtonSegment(value: AppThemeMode.system, label: Text('系统')),
          ButtonSegment(value: AppThemeMode.light, label: Text('浅色')),
          ButtonSegment(value: AppThemeMode.dark, label: Text('深色')),
        ],
        selected: {_settings.themeMode},
        onSelectionChanged: (s) =>
            setState(() => _settings.themeMode = s.first),
        showSelectedIcon: false,
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () => _navigateToPicker<AppThemeMode>(
        title: '主题风格',
        items: AppThemeMode.values,
        value: _settings.themeMode,
        labelBuilder: _themeModeLabel,
        onSelected: (mode) => setState(() => _settings.themeMode = mode),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_themeModeLabel(_settings.themeMode)),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  // ========== 下载设置 ==========

  Widget _buildDownloadSection() {
    final children = <Widget>[
      ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        title: const Text('同时下载数'),
        trailing: SizedBox(
          width: 60,
          child: TextField(
            controller: _concurrentController,
            keyboardType: const TextInputType.numberWithOptions(),
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              _ConcurrentDownloadsFormatter(),
            ],
            textAlign: TextAlign.right,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
            onChanged: (value) {
              final n = int.tryParse(value);
              if (n != null && n >= 1 && n <= 10) {
                _settings.maxConcurrentDownloads = n;
              }
            },
          ),
        ),
      ),
    ];

    if (_settings.isMobile) {
      children.add(
        SwitchListTile(
          title: const Text('移动网络下载'),
          value: _settings.mobileNetworkEnabled ?? false,
          onChanged: (value) => setState(() {
            _settings.mobileNetworkEnabled = value;
          }),
        ),
      );
      children.add(_buildMobileDownloadPathTile());
    }

    if (_settings.isDesktop) {
      children.add(_buildDesktopDownloadPathTile());
    }

    return _SectionCard(title: '下载设置', children: children);
  }

  Widget _buildMobileDownloadPathTile() {
    return ListTile(
      title: const Text('下载位置'),
      trailing: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => _navigateToPicker<MobileDownloadLocation>(
          title: '下载位置',
          items: MobileDownloadLocation.values,
          value: _settings.mobileDownloadLocation,
          labelBuilder: (loc) => loc.label,
          onSelected: (loc) => _onMobileDownloadLocationChanged(loc),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_settings.mobileDownloadLocation.label),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  /// 移动端下载位置变更处理（含权限检查）
  Future<void> _onMobileDownloadLocationChanged(
    MobileDownloadLocation newLocation,
  ) async {
    if (newLocation == MobileDownloadLocation.downloads && Platform.isAndroid) {
      final status = await Permission.storage.request();
      if (!status.isGranted) {
        if (mounted) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('权限不足'),
              content: const Text('存储权限未授予，无法切换到下载目录'),
              actions: [
                TextButton(
                  child: const Text('确定'),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
          );
        }
        return;
      }
    }

    setState(() => _settings.mobileDownloadLocation = newLocation);
    await _loadDownloadPathDisplay();
  }

  Widget _buildDesktopDownloadPathTile() {
    final displayPath = _desktopDownloadPathDisplay;
    final valueText = displayPath.isNotEmpty
        ? displayPath
        : _settings.effectiveDownloadPath;

    return ListTile(
      title: const Text('下载路径'),
      trailing: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: _pickDesktopFolder,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    valueText,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 桌面端文件夹选择
  Future<void> _pickDesktopFolder() async {
    final path = await FilePicker.getDirectoryPath();
    if (path != null && path.isNotEmpty && mounted) {
      setState(() {
        _settings.downloadPath = path;
        _desktopDownloadPathDisplay = path;
      });
    }
  }

  // ========== 代理 ==========

  Widget _buildProxySection() {
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            const Text("代理"),
            const Spacer(),
            Transform.scale(
              scale: 0.7,
              child: Switch(
                value: _settings.proxyEnabled,
                onChanged: (v) => setState(() => _settings.proxyEnabled = v),
              ),
            ),
          ],
        ),
      ),
    ];

    if (_settings.proxyEnabled) {
      rows.addAll([
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Text('服务器'),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: '代理服务器地址',
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  textAlign: TextAlign.right,
                  onChanged: (value) => _settings.proxyHost = value,
                ),
              ),
            ],
          ),
        ),
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          title: const Text('端口'),
          trailing: SizedBox(
            width: 80,
            child: TextField(
              controller: _proxyPortController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: '1-65535',
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
              textAlign: TextAlign.right,
              onChanged: (value) {
                final port = int.tryParse(value) ?? 0;
                _settings.proxyPort = port.clamp(0, 65535);
              },
            ),
          ),
        ),
        SwitchListTile(
          title: const Text('认证'),
          value: _settings.proxyAuthEnabled,
          onChanged: (v) => setState(() => _settings.proxyAuthEnabled = v),
        ),
      ]);

      if (_settings.proxyAuthEnabled) {
        rows.addAll([
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: const Text('用户名'),
            trailing: SizedBox(
              width: 160,
              child: TextField(
                controller: _proxyUsernameController,
                decoration: const InputDecoration(
                  hintText: '代理认证用户名',
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
                textAlign: TextAlign.right,
                onChanged: (value) => _settings.proxyUsername = value,
              ),
            ),
          ),
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: const Text('密码'),
            trailing: SizedBox(
              width: 160,
              child: TextField(
                controller: _proxyPasswordController,
                obscureText: true,
                decoration: const InputDecoration(
                  hintText: '代理认证密码',
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
                textAlign: TextAlign.right,
                onChanged: (value) => _settings.proxyPassword = value,
              ),
            ),
          ),
        ]);
      }

      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            '你的凭证可能以不加密方式发送',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
        ),
      );
    }

    return _SectionCard(title: '代理', children: rows);
  }
}

/// 通用分组卡片
class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 限制输入值为 1-10
class _ConcurrentDownloadsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final n = int.tryParse(newValue.text);
    if (n == null || n < 1 || n > 10) return oldValue;
    return newValue;
  }
}

/// 设置页面（独立导航时使用）
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: const SettingsBody(),
    );
  }
}
