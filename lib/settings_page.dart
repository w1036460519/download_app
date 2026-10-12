import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'components/common/colors.dart';
import 'components/common/sizes.dart';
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
    _proxyPortController = TextEditingController(
      text: _engine.proxyPort > 0 ? _engine.proxyPort.toString() : '',
    );
    _proxyUsernameController = TextEditingController(
      text: _engine.proxyUsername,
    );
    _proxyPasswordController = TextEditingController(
      text: _engine.proxyPassword,
    );
    // 限速与分享率：0 为默认值，输入框置空以展示占位提示。
    _downloadLimitController = TextEditingController(
      text: _engine.downloadRateLimitKbps > 0
          ? _engine.downloadRateLimitKbps.toString()
          : '',
    );
    _uploadLimitController = TextEditingController(
      text: _engine.uploadRateLimitKbps > 0
          ? _engine.uploadRateLimitKbps.toString()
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isCompact = !ResponsiveValue.hasSidebar(context);
    return ListenableBuilder(
      listenable: _engine,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: _settings,
          builder: (context, child) {
            return Container(
              color: AppleColors.groupedBackground(brightness),
              // 紧凑模式隐藏滚动条，其他模式显示滚动条
              child: isCompact
                  ? ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: _buildScrollContent(),
                    )
                  : _buildScrollContent(),
            );
          },
        );
      },
    );
  }

  Widget _buildScrollContent() {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        _buildAppearanceSection(),
        _buildTransferSection(),
        _buildSeedingSection(),
        _buildNotificationSection(),
        _buildProxySection(),
      ],
    );
  }

  // ========== 外观 ==========

  Widget _buildAppearanceSection() {
    final screenType = ScreenBreakpoints.typeOf(
      MediaQuery.sizeOf(context).width,
    );
    return CupertinoFormSection.insetGrouped(
      header: Row(
        children: [
          Icon(
            Icons.palette,
            size: AppleSizes.body(screenType) * 1.4,
            color: const Color(0xFFAF52DE),
          ),
          const SizedBox(width: 8),
          const Text('外观'),
        ],
      ),
      children: [
        CupertinoFormRow(
          prefix: const Text('主题风格'),
          child: _buildThemeTrailing(),
        ),
      ],
    );
  }

  Widget _buildThemeTrailing() {
    final brightness = Theme.of(context).brightness;
    final screenType = ScreenBreakpoints.typeOf(
      MediaQuery.sizeOf(context).width,
    );
    final unselectedColor = AppleColors.label(brightness);
    return SegmentedButton<AppThemeMode>(
      showSelectedIcon: false,
      style: ButtonStyle(
        alignment: Alignment.center,
        shape: WidgetStateProperty.all(const StadiumBorder()),
        side: WidgetStateProperty.all(BorderSide.none),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        textStyle: WidgetStateProperty.all(
          TextStyle(
            fontSize: AppleSizes.body(screenType),
            fontWeight: screenType == ScreenType.expanded
                ? FontWeight.w600
                : FontWeight.w400,
          ),
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return unselectedColor;
        }),
        iconColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return unselectedColor;
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppleColors.highlight(brightness);
          }
          return brightness == Brightness.dark
              ? const Color(0xFF353535)
              : const Color(0xFFE4E4E4);
        }),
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
    final screenType = ScreenBreakpoints.typeOf(
      MediaQuery.sizeOf(context).width,
    );
    final displayPath = _settings.effectiveDownloadPath;

    final children = <Widget>[
      // 同时下载数（CupertinoSlider 无拖拽气泡，旁侧数值文本显示当前值）
      CupertinoFormRow(
        // prefix 字体由 FormRow 内部注入主题 textStyle（字号随全局分档）
        prefix: const Text('同时下载数'),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 数值继承全局 DefaultTextStyle（与主题 textStyle 同源分档）
            Text('${_engine.maxConcurrentDownloads}'),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: CupertinoSlider(
                value: _engine.maxConcurrentDownloads.toDouble(),
                min: 1,
                max: 10,
                divisions: 9,
                // 选中色缺省取 CupertinoTheme.primaryColor（根注入的主题蓝）
                onChanged: (value) {
                  setState(
                    () => _engine.maxConcurrentDownloads = value.round(),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      // 下载/上传限速
      CupertinoFormRow(
        prefix: const Text('下载/上传限速'),
        child: AdaptSwitch(
          value: _engine.speedLimitEnabled,
          onChanged: (v) => setState(() => _engine.speedLimitEnabled = v),
        ),
      ),
      // 限速开启时显示输入框（展开语法条件插入两行）
      if (_engine.speedLimitEnabled) ...[
        CupertinoFormRow(
          prefix: const Text('下载限速'),
          child: SizedBox(
            width: 200,
            child: CupertinoTextField(
              controller: _downloadLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.right,
              placeholder: 'KB/s',
              onChanged: (value) => setState(
                () => _engine.downloadRateLimitKbps = int.tryParse(value) ?? 0,
              ),
            ),
          ),
        ),
        CupertinoFormRow(
          prefix: const Text('上传限速'),
          child: SizedBox(
            width: 200,
            child: CupertinoTextField(
              controller: _uploadLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.right,
              placeholder: 'KB/s',
              onChanged: (value) => setState(
                () => _engine.uploadRateLimitKbps = int.tryParse(value) ?? 0,
              ),
            ),
          ),
        ),
      ],
      // 移动网络下载开关（仅移动端）
      if (_settings.isMobile)
        CupertinoFormRow(
          prefix: const Text('移动网络下载'),
          child: AdaptSwitch(
            value: _settings.mobileNetworkEnabled ?? false,
            onChanged: (v) =>
                setState(() => _settings.mobileNetworkEnabled = v),
          ),
        ),
      // 下载路径（仅桌面端宽屏显示，整行可点选目录；移动端路径不可配置）
      if (_settings.isDesktop && screenType == ScreenType.expanded)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pickFolder,
          child: CupertinoFormRow(
            prefix: const Text('下载路径'),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Tooltip(
                    message: displayPath,
                    child: Text(
                      displayPath,
                      // 值文本用 secondaryLabel，字号继承全局 DefaultTextStyle 分档
                      style: TextStyle(
                        color: CupertinoColors.secondaryLabel.resolveFrom(
                          context,
                        ),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.right,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.chevron_right,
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
    return CupertinoFormSection.insetGrouped(
      header: Row(
        children: [
          Icon(
            Icons.download,
            size: AppleSizes.body(screenType) * 1.4,
            color: AppleColors.blue(brightness),
          ),
          const SizedBox(width: 8),
          // 字体用 FormSection 默认小节头样式（13pt secondaryLabel）
          const Text('传输设置'),
        ],
      ),
      children: children,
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
    final screenType = ScreenBreakpoints.typeOf(
      MediaQuery.sizeOf(context).width,
    );
    return CupertinoFormSection.insetGrouped(
      header: Row(
        children: [
          Icon(
            Icons.cloud_upload,
            size: AppleSizes.body(screenType) * 1.4,
            color: const Color(0xFF34C759),
          ),
          const SizedBox(width: 8),
          const Text('BT 做种'),
        ],
      ),
      children: [
        CupertinoFormRow(
          prefix: const Text('分享'),
          child: AdaptSwitch(
            value: _engine.seedingEnabled,
            onChanged: (v) => setState(() => _engine.seedingEnabled = v),
          ),
        ),
        if (_engine.seedingEnabled)
          CupertinoFormRow(
            prefix: const Text('分享上限'),
            child: Text(
              '3倍',
              style: TextStyle(
                color: CupertinoColors.secondaryLabel.resolveFrom(context),
              ),
            ),
          ),
      ],
    );
  }

  // ========== 通知 ==========

  Widget _buildNotificationSection() {
    final screenType = ScreenBreakpoints.typeOf(
      MediaQuery.sizeOf(context).width,
    );
    return CupertinoFormSection.insetGrouped(
      header: Row(
        children: [
          Icon(
            Icons.notifications,
            size: AppleSizes.body(screenType) * 1.4,
            color: const Color(0xFFFF9500),
          ),
          const SizedBox(width: 8),
          const Text('通知'),
        ],
      ),
      children: [
        CupertinoFormRow(
          prefix: const Text('任务完成提示'),
          child: AdaptSwitch(
            value: _settings.notifyOnComplete,
            onChanged: (v) => setState(() => _settings.notifyOnComplete = v),
          ),
        ),
      ],
    );
  }

  // ========== 代理 ==========

  Widget _buildProxySection() {
    final screenType = ScreenBreakpoints.typeOf(
      MediaQuery.sizeOf(context).width,
    );
    return CupertinoFormSection.insetGrouped(
      header: Row(
        children: [
          Icon(
            Icons.security,
            size: AppleSizes.body(screenType) * 1.4,
            color: const Color(0xFF5AC8FA),
          ),
          const SizedBox(width: 8),
          const Text('代理设置'),
        ],
      ),
      children: [
        // 代理开关
        CupertinoFormRow(
          prefix: const Text('代理'),
          child: AdaptSwitch(
            value: _engine.proxyEnabled,
            onChanged: (v) => setState(() => _engine.proxyEnabled = v),
          ),
        ),
        // 代理开启后显示配置行
        if (_engine.proxyEnabled) ...[
          CupertinoFormRow(
            prefix: const Text('服务器'),
            child: SizedBox(
              width: 200,
              child: CupertinoTextField(
                controller: _proxyHostController,
                textAlign: TextAlign.right,
                placeholder: '代理服务器地址',
                onChanged: (value) => _engine.proxyHost = value,
              ),
            ),
          ),
          CupertinoFormRow(
            prefix: const Text('端口'),
            child: SizedBox(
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
          CupertinoFormRow(
            prefix: const Text('认证'),
            child: AdaptSwitch(
              value: _engine.proxyAuthEnabled,
              onChanged: (v) => setState(() => _engine.proxyAuthEnabled = v),
            ),
          ),
          // 认证开启后显示用户名/密码
          if (_engine.proxyAuthEnabled) ...[
            CupertinoFormRow(
              prefix: const Text('用户名'),
              child: SizedBox(
                width: 200,
                child: CupertinoTextField(
                  controller: _proxyUsernameController,
                  textAlign: TextAlign.right,
                  placeholder: '代理认证用户名',
                  onChanged: (value) => _engine.proxyUsername = value,
                ),
              ),
            ),
            CupertinoFormRow(
              prefix: const Text('密码'),
              child: SizedBox(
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
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: const SafeArea(child: SettingsBody()),
    );
  }
}
