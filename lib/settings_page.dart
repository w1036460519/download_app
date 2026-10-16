import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

import 'components/common/colors.dart';
import 'components/common/sizes.dart';
import 'components/dropdown/cupertino_dropdown.dart';
import 'components/switch/adapt_switch.dart';
import 'engine/engine_config.dart';
import 'settings_manager.dart';
import 'utils/responsive_layout.dart';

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
  final EngineConfig _engine = EngineConfig.instance;
  final ScrollController _scrollController = ScrollController();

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
    _scrollController.dispose();
    _proxyHostController.dispose();
    _proxyPortController.dispose();
    _proxyUsernameController.dispose();
    _proxyPasswordController.dispose();
    _downloadLimitController.dispose();
    _uploadLimitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _engine,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: _settings,
          builder: (context, child) {
            return CupertinoScrollbar(
              controller: _scrollController,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                child: _buildScrollContent(),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildScrollContent() {
    return ListView(
      controller: _scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        const SizedBox(height: 8),
        _buildAppearanceSection(),
        _buildTransferSection(),
        _buildSeedingSection(),
        _buildNotificationSection(),
        _buildProxySection(),
        const SizedBox(height: 8),
      ],
    );
  }

  // ========== 外观 ==========

  Widget _buildAppearanceSection() {
    return CupertinoFormSection.insetGrouped(
      backgroundColor: CupertinoColors.transparent,
      children: [_buildFormRow(const Text('主题风格'), _buildThemeTrailing())],
    );
  }

  Widget _buildThemeTrailing() {
    final selected = _settings.themeMode;
    final textStyle = CupertinoTheme.of(context).textTheme.textStyle;
    final textColor = textStyle.color;
    final fontSize = textStyle.fontSize;

    Widget segmentChild({required IconData icon, required String label, required AppThemeMode value}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: textColor, size: fontSize),
            const SizedBox(width: 4),
            Text(label, style: textStyle),
          ],
        ),
      );
    }

    return CupertinoSlidingSegmentedControl<AppThemeMode>(
      children: <AppThemeMode, Widget>{
        AppThemeMode.system: segmentChild(
          icon: CupertinoIcons.circle_lefthalf_fill,
          label: '系统',
          value: AppThemeMode.system,
        ),
        AppThemeMode.light: segmentChild(icon: CupertinoIcons.sun_max, label: '浅色', value: AppThemeMode.light),
        AppThemeMode.dark: segmentChild(icon: CupertinoIcons.moon, label: '深色', value: AppThemeMode.dark),
      },
      onValueChanged: (value) {
        if (value != null) setState(() => _settings.themeMode = value);
      },
      groupValue: selected,
    );
  }

  // ========== 传输设置 ==========

  Widget _buildTransferSection() {
    final brightness = CupertinoTheme.of(context).brightness ?? Brightness.light;
    final screenType = ScreenTypeProvider.of(context);
    final displayPath = _settings.effectiveDownloadPath;

    final children = <Widget>[
      // 同时下载数（CupertinoMenuAnchor 上下文菜单）
      _buildFormRow(
        const Text('同时下载数'),
        CupertinoDropdown<int>(
          value: _engine.maxConcurrentDownloads,
          items: List.generate(10, (i) => i + 1),
          labelBuilder: (v) => '$v 个任务',
          onChanged: (v) => setState(() => _engine.maxConcurrentDownloads = v!),
        ),
      ),
      // 下载/上传限速
      _buildFormRow(
        const Text('下载/上传限速'),
        AdaptSwitch(value: _engine.speedLimitEnabled, onChanged: (v) => setState(() => _engine.speedLimitEnabled = v)),
      ),
      // 限速开启时显示输入框（展开语法条件插入两行）
      if (_engine.speedLimitEnabled) ...[
        _buildFormRow(
          const Text('下载限速'),
          SizedBox(
            width: 200,
            child: CupertinoTextField(
              controller: _downloadLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.right,
              placeholder: 'KB/s',
              onChanged: (value) => setState(() => _engine.downloadRateLimitKbps = int.tryParse(value) ?? 0),
            ),
          ),
        ),
        _buildFormRow(
          const Text('上传限速'),
          SizedBox(
            width: 200,
            child: CupertinoTextField(
              controller: _uploadLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.right,
              placeholder: 'KB/s',
              onChanged: (value) => setState(() => _engine.uploadRateLimitKbps = int.tryParse(value) ?? 0),
            ),
          ),
        ),
      ],
      // 移动网络下载开关（仅移动端）
      if (_settings.isMobile)
        _buildFormRow(
          const Text('移动网络下载'),
          AdaptSwitch(
            value: _settings.mobileNetworkEnabled ?? false,
            onChanged: (v) => setState(() => _settings.mobileNetworkEnabled = v),
          ),
        ),
      // 下载路径（仅桌面端宽屏显示，整行可点选目录；移动端路径不可配置）
      if (_settings.isDesktop && screenType == ScreenType.expanded)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pickFolder,
          child: _buildFormRow(
            const Text('下载路径'),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    displayPath,
                    // 值文本用 secondaryLabel，字号继承全局 DefaultTextStyle 分档
                    style: TextStyle(color: CupertinoColors.secondaryLabel.resolveFrom(context)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.right,
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    CupertinoIcons.chevron_right,
                    size: AppleSizes.title3(screenType),
                    color: AppleColors.label(brightness),
                  ),
                ),
              ],
            ),
          ),
        ),
    ];

    // 试点：用 CupertinoFormSection 替代 _SectionCard（使用默认样式）
    return CupertinoFormSection.insetGrouped(backgroundColor: CupertinoColors.transparent, children: children);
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
    return CupertinoFormSection.insetGrouped(
      backgroundColor: CupertinoColors.transparent,
      children: [
        _buildFormRow(
          const Text('分享'),
          AdaptSwitch(value: _engine.seedingEnabled, onChanged: (v) => setState(() => _engine.seedingEnabled = v)),
        ),
        if (_engine.seedingEnabled)
          _buildFormRow(
            const Text('分享上限'),
            Text('3倍', style: TextStyle(color: CupertinoColors.secondaryLabel.resolveFrom(context))),
          ),
      ],
    );
  }

  Widget _buildFormRow(Widget? prefix, Widget child) {
    return CupertinoFormRow(
      prefix: SizedBox(child: Center(child: prefix)),
      child: child,
    );
  }

  // ========== 通知 ==========

  Widget _buildNotificationSection() {
    return CupertinoFormSection.insetGrouped(
      backgroundColor: CupertinoColors.transparent,
      children: [
        _buildFormRow(
          const Text('任务完成提示'),
          AdaptSwitch(
            value: _settings.notifyOnComplete,
            onChanged: (v) => setState(() => _settings.notifyOnComplete = v),
          ),
        ),
      ],
    );
  }

  // ========== 代理 ==========

  Widget _buildProxySection() {
    return CupertinoFormSection.insetGrouped(
      backgroundColor: CupertinoColors.transparent,
      children: [
        // 代理开关
        _buildFormRow(
          const Text('代理'),
          AdaptSwitch(value: _engine.proxyEnabled, onChanged: (v) => setState(() => _engine.proxyEnabled = v)),
        ),
        // 代理开启后显示配置行
        if (_engine.proxyEnabled) ...[
          _buildFormRow(
            const Text('服务器'),
            SizedBox(
              width: 200,
              child: CupertinoTextField(
                controller: _proxyHostController,
                textAlign: TextAlign.right,
                placeholder: '代理服务器地址',
                onChanged: (value) => _engine.proxyHost = value,
              ),
            ),
          ),
          _buildFormRow(
            const Text('端口'),
            SizedBox(
              width: 200,
              child: CupertinoTextField(
                controller: _proxyPortController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.right,
                placeholder: '1-65535',
                onChanged: (value) {
                  final port = int.tryParse(value) ?? 0;
                  _engine.proxyPort = port.clamp(0, 65535);
                },
              ),
            ),
          ),
          // 认证开关
          _buildFormRow(
            const Text('认证'),
            AdaptSwitch(
              value: _engine.proxyAuthEnabled,
              onChanged: (v) => setState(() => _engine.proxyAuthEnabled = v),
            ),
          ),
          // 认证开启后显示用户名/密码
          if (_engine.proxyAuthEnabled) ...[
            _buildFormRow(
              const Text('用户名'),
              SizedBox(
                width: 200,
                child: CupertinoTextField(
                  controller: _proxyUsernameController,
                  textAlign: TextAlign.right,
                  placeholder: '代理认证用户名',
                  onChanged: (value) => _engine.proxyUsername = value,
                ),
              ),
            ),
            _buildFormRow(
              const Text('密码'),
              SizedBox(
                width: 200,
                child: CupertinoTextField(
                  controller: _proxyPasswordController,
                  obscureText: true,
                  textAlign: TextAlign.right,
                  placeholder: '代理认证密码',
                  onChanged: (value) => _engine.proxyPassword = value,
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// 设置页面（独立导航时使用）
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(middle: Text('设置')),
      child: SettingsBody(),
    );
  }
}
