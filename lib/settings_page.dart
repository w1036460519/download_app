import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'components/animations.dart';
import 'components/number_stepper.dart';
import 'components/picker_page.dart';
import 'settings_manager.dart';

/// 设置内容体（可嵌入任意容器）
///
/// 包含外观、下载、代理三个设置分组。
/// 统一使用 Padding + Row 布局，标签左对齐，控件右对齐。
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
        SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('主题风格'),
                const Spacer(),
                _buildThemeTrailing(),
              ],
            ),
          ),
        ),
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
      onSelectionChanged: (s) => setState(() => _settings.themeMode = s.first),
      showSelectedIcon: false,
    );
  }

  // ========== 下载设置 ==========

  Widget _buildDownloadSection() {
    final children = <Widget>[
      // 同时下载数步进器行
      SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Text('同时下载数'),
              const Spacer(),
              NumberStepper(
                value: _settings.maxConcurrentDownloads,
                min: 1,
                max: 10,
                onChanged: (v) =>
                    setState(() => _settings.maxConcurrentDownloads = v),
              ),
            ],
          ),
        ),
      ),
    ];

    if (_settings.isMobile) {
      children.addAll([
        const Divider(height: 1, thickness: 0.5),
        // 移动网络下载开关行
        SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('移动网络下载'),
                const Spacer(),
                Transform.scale(
                  scale: 0.7,
                  child: Switch(
                    value: _settings.mobileNetworkEnabled ?? false,
                    onChanged: (v) =>
                        setState(() => _settings.mobileNetworkEnabled = v),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1, thickness: 0.5),
        // 下载位置选择行
        SizedBox(height: 44, child: _buildMobileDownloadPathRow()),
      ]);
    }

    if (_settings.isDesktop) {
      children.addAll([
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Divider(height: 1, thickness: 0.5),
        ),
        // 下载路径选择行
        SizedBox(height: 44, child: _buildDesktopDownloadPathRow()),
      ]);
    }

    return _SectionCard(title: '下载设置', children: children);
  }

  Widget _buildMobileDownloadPathRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const Text('下载位置'),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _navigateToPicker<MobileDownloadLocation>(
                title: '下载位置',
                items: MobileDownloadLocation.values,
                value: _settings.mobileDownloadLocation,
                labelBuilder: (loc) => loc.label,
                onSelected: (loc) => _onMobileDownloadLocationChanged(loc),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(_settings.mobileDownloadLocation.label),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: CupertinoColors.placeholderText.resolveFrom(context),
                  ),
                ],
              ),
            ),
          ),
        ],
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

  Widget _buildDesktopDownloadPathRow() {
    final displayPath = _desktopDownloadPathDisplay;
    final valueText = displayPath.isNotEmpty
        ? displayPath
        : _settings.effectiveDownloadPath;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          const Text('下载路径'),
          const SizedBox(width: 16),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _pickDesktopFolder,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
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
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: CupertinoColors.placeholderText.resolveFrom(context),
                  ),
                ],
              ),
            ),
          ),
        ],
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
      // 代理开关行 + 全宽分割线
      SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Text('代理'),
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
      ),
      const Divider(height: 1, thickness: 0.5),
    ];

    if (_settings.proxyEnabled) {
      rows.addAll([
        // 服务器输入行 + 缩进分割线
        SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('服务器'),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _proxyHostController,
                    decoration: const InputDecoration(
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
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Divider(height: 1, thickness: 0.5),
        ),
        // 端口输入行 + 缩进分割线
        SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('端口'),
                const SizedBox(width: 16),
                Expanded(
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
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (value) {
                      final port = int.tryParse(value) ?? 0;
                      _settings.proxyPort = port.clamp(0, 65535);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Divider(height: 1, thickness: 0.5),
        ),
        // 认证开关行 + 全宽分割线
        SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('认证'),
                const Spacer(),
                Transform.scale(
                  scale: 0.7,
                  child: Switch(
                    value: _settings.proxyAuthEnabled,
                    onChanged: (v) =>
                        setState(() => _settings.proxyAuthEnabled = v),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1, thickness: 0.5),
      ]);

      if (_settings.proxyAuthEnabled) {
        rows.addAll([
          // 用户名输入行 + 缩进分割线
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Text('用户名'),
                  const SizedBox(width: 16),
                  Expanded(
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
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Divider(height: 1, thickness: 0.5),
          ),
          // 密码输入行（最后一行，无分割线）
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Text('密码'),
                  const SizedBox(width: 16),
                  Expanded(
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
                ],
              ),
            ),
          ),
        ]);
      }
    }
    return _SectionCard(title: '代理设置', children: rows);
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
