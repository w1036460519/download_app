import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'components/common/colors.dart';
import 'components/dropdown/adapt_dropdown.dart';
import 'components/switch/adapt_switch.dart';
import 'settings_manager.dart';

/// 设置内容体（可嵌入任意容器）
///
/// 包含外观、下载、限速、做种、通知、代理六个设置分组。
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
  late TextEditingController _downloadLimitController;
  late TextEditingController _uploadLimitController;
  late TextEditingController _seedRatioController;

  @override
  void initState() {
    super.initState();
    _initControllers();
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
    // 限速与分享率：0 为默认值，输入框置空以展示占位提示。
    _downloadLimitController = TextEditingController(
      text: _settings.downloadRateLimitKbps > 0
          ? _settings.downloadRateLimitKbps.toString()
          : '',
    );
    _uploadLimitController = TextEditingController(
      text: _settings.uploadRateLimitKbps > 0
          ? _settings.uploadRateLimitKbps.toString()
          : '',
    );
    _seedRatioController = TextEditingController(
      text: _settings.seedRatioLimit > 0
          ? _settings.seedRatioLimit.toString()
          : '',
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
    _seedRatioController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, child) {
        return Container(
          color: AppleColors.background(brightness),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              _buildAppearanceSection(),
              _buildTransferSection(),
              _buildSeedingSection(),
              _buildNotificationSection(),
              _buildProxySection(),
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
      style: SegmentedButton.styleFrom(
        shape: const ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      segments: const [
        ButtonSegment(
          value: AppThemeMode.system,
          icon: Icon(Icons.contrast),
          label: Text('系统'),
        ),
        ButtonSegment(
          value: AppThemeMode.light,
          icon: Icon(Icons.light_mode),
          label: Text('浅色'),
        ),
        ButtonSegment(
          value: AppThemeMode.dark,
          icon: Icon(Icons.dark_mode),
          label: Text('深色'),
        ),
      ],
      selected: {_settings.themeMode},
      onSelectionChanged: (values) =>
          setState(() => _settings.themeMode = values.first),
    );
  }

  // ========== 传输设置 ==========

  Widget _buildTransferSection() {
    final brightness = Theme.of(context).brightness;
    final children = <Widget>[
      // 同时下载数
      ListTile(
        title: const Text('同时下载数'),
        trailing: AdaptDropdown<int>(
          value: _settings.maxConcurrentDownloads,
          items: List.generate(10, (i) => i + 1),
          labelBuilder: (v) => '$v',
          triggerLabelBuilder: (v) => '$v 个任务',
          brightness: brightness,
          onChanged: (v) {
            if (v != null) {
              setState(() => _settings.maxConcurrentDownloads = v);
            }
          },
        ),
      ),
      // 下载限速
      _buildFieldTile(
        label: '下载限速',
        controller: _downloadLimitController,
        hint: 'KB/s，0=不限',
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (value) => setState(
          () => _settings.downloadRateLimitKbps = int.tryParse(value) ?? 0,
        ),
      ),
      // 上传限速
      _buildFieldTile(
        label: '上传限速',
        controller: _uploadLimitController,
        hint: 'KB/s，0=不限',
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (value) => setState(
          () => _settings.uploadRateLimitKbps = int.tryParse(value) ?? 0,
        ),
      ),
    ];

    if (_settings.isMobile) {
      // 移动网络下载开关
      children.add(
        ListTile(
          title: const Text('移动网络下载'),
          trailing: AdaptSwitch(
            value: _settings.mobileNetworkEnabled ?? false,
            onChanged: (v) =>
                setState(() => _settings.mobileNetworkEnabled = v),
          ),
        ),
      );
    }

    // iOS 沙盒限制隐藏路径配置；其他所有平台（Android/macOS/Windows/Linux）显示
    if (!Platform.isIOS) {
      children.add(_buildDownloadPathTile());
    }

    return _SectionCard(title: '传输设置', children: children);
  }

  /// 通用下载路径行（桌面端 + Android，点击选择目录）
  Widget _buildDownloadPathTile() {
    return ListTile(
      title: const Text('下载路径'),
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
      });
    }
  }

  // ========== BT 做种 ==========

  Widget _buildSeedingSection() {
    // 负值代表永久做种，与“分享率上限”互斥展示。
    final forever = _settings.seedRatioLimit < 0;
    final rows = <Widget>[
      ListTile(
        title: const Text('完成后持续做种'),
        trailing: AdaptSwitch(
          value: forever,
          onChanged: (v) =>
              setState(() => _settings.seedRatioLimit = v ? -1 : 0),
        ),
      ),
    ];

    if (!forever) {
      rows.add(
        _buildFieldTile(
          label: '分享率上限',
          controller: _seedRatioController,
          hint: '0=默认',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          onChanged: (value) => setState(
            () => _settings.seedRatioLimit = double.tryParse(value) ?? 0,
          ),
        ),
      );
    }
    return _SectionCard(title: 'BT 做种', children: rows);
  }

  // ========== 通知 ==========

  Widget _buildNotificationSection() {
    return _SectionCard(
      title: '通知',
      children: [
        ListTile(
          title: const Text('任务完成提示'),
          trailing: AdaptSwitch(
            value: _settings.notifyOnComplete,
            onChanged: (v) => setState(() => _settings.notifyOnComplete = v),
          ),
        ),
      ],
    );
  }

  // ========== 代理 ==========

  Widget _buildProxySection() {
    final rows = <Widget>[
      // 代理开关
      ListTile(
        title: const Text('代理'),
        trailing: AdaptSwitch(
          value: _settings.proxyEnabled,
          onChanged: (v) => setState(() => _settings.proxyEnabled = v),
        ),
      ),
    ];

    if (_settings.proxyEnabled) {
      rows.addAll([
        _buildFieldTile(
          label: '服务器',
          controller: _proxyHostController,
          hint: '代理服务器地址',
          onChanged: (value) => _settings.proxyHost = value,
        ),
        _buildFieldTile(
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
        ListTile(
          title: const Text('认证'),
          trailing: AdaptSwitch(
            value: _settings.proxyAuthEnabled,
            onChanged: (v) => setState(() => _settings.proxyAuthEnabled = v),
          ),
        ),
      ]);

      if (_settings.proxyAuthEnabled) {
        rows.addAll([
          _buildFieldTile(
            label: '用户名',
            controller: _proxyUsernameController,
            hint: '代理认证用户名',
            onChanged: (value) => _settings.proxyUsername = value,
          ),
          _buildFieldTile(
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

  /// 文本输入行（ListTile + 右侧限宽 TextField）。
  Widget _buildFieldTile({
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
/// 背景为 [AppleColors.groupedBackground]，卡片为 [AppleColors.groupedCardBackground]，
/// 对齐 iOS/macOS Settings 默认配色。卡片内使用简单全宽分割线分隔行。
class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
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
                color: AppleColors.secondaryLabel(brightness),
              ),
            ),
          ),
          Material(
            color: AppleColors.secondaryBackground(brightness),
            borderRadius: BorderRadius.circular(10),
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
