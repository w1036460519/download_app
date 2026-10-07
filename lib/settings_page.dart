import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'components/common/colors.dart';
import 'components/common/sizes.dart';
import 'components/switch/adapt_switch.dart';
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

  /// 行标题样式（PC 端 macOS 13pt 加粗，移动端 iOS 17pt 常规）
  TextStyle _titleStyle(Brightness brightness, bool isDesktop) => TextStyle(
    fontSize: AppleSizes.body(isDesktop),
    color: AppleColors.label(brightness),
    fontWeight: isDesktop ? FontWeight.w600 : FontWeight.normal,
  );

  /// 紧凑行控件（符合 Apple HIG 44pt 行高，内容垂直居中）
  Widget _compactListTile({required Widget child}) {
    return SizedBox(height: 44, child: Center(child: child));
  }

  /// 构建居中的设置行（使用 Row 替代 ListTile，精确控制垂直居中）
  Widget _buildSettingRow({
    required Brightness brightness,
    required String title,
    required Widget trailing,
    required bool isDesktop,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      splashColor: Colors.transparent,
      hoverColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              title,
              style: _titleStyle(brightness, isDesktop),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 16),
          trailing,
        ],
      ),
    );
  }

  Widget _buildAppearanceSection() {
    final brightness = Theme.of(context).brightness;
    final isDesktop = _settings.isDesktop;
    return _SectionCard(
      title: '外观',
      icon: Icons.palette,
      iconColor: const Color(0xFFAF52DE),
      isDesktop: isDesktop,
      children: [
        _compactListTile(
          child: _buildSettingRow(
            brightness: brightness,
            title: '主题风格',
            trailing: _buildThemeTrailing(),
            isDesktop: isDesktop,
          ),
        ),
      ],
    );
  }

  Widget _buildThemeTrailing() {
    final brightness = Theme.of(context).brightness;
    final isDesktop = _settings.isDesktop;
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
            fontSize: AppleSizes.body(isDesktop),
            fontWeight: isDesktop ? FontWeight.w600 : FontWeight.w400,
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
    final isDesktop = _settings.isDesktop;
    final children = <Widget>[
      // 同时下载数（Slider 组件）
      _compactListTile(
        child: _buildSettingRow(
          brightness: brightness,
          title: '同时下载数',
          isDesktop: isDesktop,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 250),
                child: SliderTheme(
                  data: SliderThemeData(
                    // 隐藏刻度点（半径设为 0）
                    tickMarkShape: const RoundSliderTickMarkShape(
                      tickMarkRadius: 0,
                    ),
                    // 使用圆角矩形轨道形状
                    trackShape: const RoundedRectSliderTrackShape(),
                    // 轨道高度
                    trackHeight: 5,
                    // 未激活轨道颜色
                    inactiveTrackColor: AppleColors.gray4(brightness),
                  ),
                  child: Slider(
                    value: _settings.maxConcurrentDownloads.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    label: '${_settings.maxConcurrentDownloads} 个任务',
                    onChanged: (value) {
                      setState(
                        () => _settings.maxConcurrentDownloads = value.round(),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      // 限速开关
      _compactListTile(
        child: _buildSettingRow(
          brightness: brightness,
          title: '下载/上传限速',
          isDesktop: isDesktop,
          trailing: AdaptSwitch(
            value: _settings.speedLimitEnabled,
            onChanged: (v) => setState(() => _settings.speedLimitEnabled = v),
          ),
        ),
      ),
    ];

    // 限速开启时添加输入框（内部已包含分割线，不再额外添加）
    if (_settings.speedLimitEnabled) {
      children.add(_buildSpeedLimitFields(brightness, isDesktop));
    }

    if (_settings.isMobile) {
      // 移动网络下载开关
      children.add(
        _compactListTile(
          child: _buildSettingRow(
            brightness: brightness,
            title: '移动网络下载',
            isDesktop: isDesktop,
            trailing: AdaptSwitch(
              value: _settings.mobileNetworkEnabled ?? false,
              onChanged: (v) =>
                  setState(() => _settings.mobileNetworkEnabled = v),
            ),
          ),
        ),
      );
    }

    // 下载路径（仅 PC 端显示）
    if (_settings.isDesktop) {
      children.add(_buildDownloadPathTile());
    }

    return _SectionCard(
      title: '传输设置',
      icon: Icons.download,
      iconColor: const Color(0xFF007AFF),
      isDesktop: isDesktop,
      children: children,
    );
  }

  /// 限速输入框（带展开/收起动画，内部包含分割线）
  Widget _buildSpeedLimitFields(Brightness brightness, bool isDesktop) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child: _settings.speedLimitEnabled
          ? Column(
              children: [
                // 下载限速
                _buildFieldTile(
                  label: '下载限速',
                  controller: _downloadLimitController,
                  hint: 'KB/s',
                  isDesktop: isDesktop,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => setState(
                    () => _settings.downloadRateLimitKbps =
                        int.tryParse(value) ?? 0,
                  ),
                ),
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: AppleColors.separator(brightness),
                ),
                // 上传限速
                _buildFieldTile(
                  label: '上传限速',
                  controller: _uploadLimitController,
                  hint: 'KB/s',
                  isDesktop: isDesktop,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => setState(
                    () => _settings.uploadRateLimitKbps =
                        int.tryParse(value) ?? 0,
                  ),
                ),
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: AppleColors.separator(brightness),
                ),
              ],
            )
          : const SizedBox.shrink(),
    );
  }

  /// 下载路径行（PC 端可配置路径）
  Widget _buildDownloadPathTile() {
    final brightness = Theme.of(context).brightness;
    final isDesktop = _settings.isDesktop;
    final currentPath = _settings.effectiveDownloadPath;
    final displayPath = currentPath.isNotEmpty ? currentPath : '未设置';
    return _compactListTile(
      child: _buildSettingRow(
        brightness: brightness,
        title: '下载路径',
        isDesktop: isDesktop,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Tooltip(
                message: displayPath,
                child: Text(
                  displayPath,
                  style: TextStyle(
                    fontSize: AppleSizes.body(isDesktop),
                    color: AppleColors.secondaryLabel(brightness),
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
                size: AppleSizes.title3(isDesktop),
                color: AppleColors.label(brightness),
              ),
            ),
          ],
        ),
        onTap: _pickFolder,
      ),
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
    final brightness = Theme.of(context).brightness;
    final isDesktop = _settings.isDesktop;
    final rows = <Widget>[
      _compactListTile(
        child: _buildSettingRow(
          brightness: brightness,
          title: '分享',
          isDesktop: isDesktop,
          trailing: AdaptSwitch(
            value: _settings.seedingEnabled,
            onChanged: (v) => setState(() => _settings.seedingEnabled = v),
          ),
        ),
      ),
    ];

    if (_settings.seedingEnabled) {
      rows.add(
        _compactListTile(
          child: _buildSettingRow(
            brightness: brightness,
            title: '分享上限',
            isDesktop: isDesktop,
            trailing: Text(
              '3倍',
              style: TextStyle(
                fontSize: AppleSizes.body(isDesktop),
                color: AppleColors.secondaryLabel(brightness),
              ),
            ),
          ),
        ),
      );
    }
    return _SectionCard(
      title: 'BT 做种',
      icon: Icons.cloud_upload,
      iconColor: const Color(0xFF34C759),
      isDesktop: isDesktop,
      children: rows,
    );
  }

  // ========== 通知 ==========

  Widget _buildNotificationSection() {
    final brightness = Theme.of(context).brightness;
    final isDesktop = _settings.isDesktop;
    return _SectionCard(
      title: '通知',
      icon: Icons.notifications,
      iconColor: const Color(0xFFFF9500),
      isDesktop: isDesktop,
      children: [
        _compactListTile(
          child: _buildSettingRow(
            brightness: brightness,
            title: '任务完成提示',
            isDesktop: isDesktop,
            trailing: AdaptSwitch(
              value: _settings.notifyOnComplete,
              onChanged: (v) => setState(() => _settings.notifyOnComplete = v),
            ),
          ),
        ),
      ],
    );
  }

  // ========== 代理 ==========

  Widget _buildProxySection() {
    final brightness = Theme.of(context).brightness;
    final isDesktop = _settings.isDesktop;
    final rows = <Widget>[
      // 代理开关
      _compactListTile(
        child: _buildSettingRow(
          brightness: brightness,
          title: '代理',
          isDesktop: isDesktop,
          trailing: AdaptSwitch(
            value: _settings.proxyEnabled,
            onChanged: (v) => setState(() => _settings.proxyEnabled = v),
          ),
        ),
      ),
    ];

    if (_settings.proxyEnabled) {
      rows.addAll([
        _buildFieldTile(
          label: '服务器',
          controller: _proxyHostController,
          hint: '代理服务器地址',
          isDesktop: isDesktop,
          onChanged: (value) => _settings.proxyHost = value,
        ),
        _buildFieldTile(
          label: '端口',
          controller: _proxyPortController,
          hint: '1-65535',
          isDesktop: isDesktop,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (value) {
            final port = int.tryParse(value) ?? 0;
            _settings.proxyPort = port.clamp(0, 65535);
          },
        ),
        // 认证开关
        _compactListTile(
          child: _buildSettingRow(
            brightness: brightness,
            title: '认证',
            isDesktop: isDesktop,
            trailing: AdaptSwitch(
              value: _settings.proxyAuthEnabled,
              onChanged: (v) => setState(() => _settings.proxyAuthEnabled = v),
            ),
          ),
        ),
      ]);

      if (_settings.proxyAuthEnabled) {
        rows.addAll([
          _buildFieldTile(
            label: '用户名',
            controller: _proxyUsernameController,
            hint: '代理认证用户名',
            isDesktop: isDesktop,
            onChanged: (value) => _settings.proxyUsername = value,
          ),
          _buildFieldTile(
            label: '密码',
            controller: _proxyPasswordController,
            hint: '代理认证密码',
            isDesktop: isDesktop,
            obscureText: true,
            onChanged: (value) => _settings.proxyPassword = value,
          ),
        ]);
      }
    }
    return _SectionCard(
      title: '代理设置',
      icon: Icons.security,
      iconColor: const Color(0xFF5AC8FA),
      isDesktop: isDesktop,
      children: rows,
    );
  }

  /// 文本输入行（右侧限宽 TextField）。
  Widget _buildFieldTile({
    required String label,
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    required bool isDesktop,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    bool obscureText = false,
  }) {
    final brightness = Theme.of(context).brightness;
    return _compactListTile(
      child: _buildSettingRow(
        brightness: brightness,
        title: label,
        isDesktop: isDesktop,
        trailing: SizedBox(
          width: 200,
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            obscureText: obscureText,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: AppleSizes.body(isDesktop),
              color: AppleColors.label(brightness),
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                fontSize: AppleSizes.body(isDesktop),
                color: AppleColors.placeholderText(brightness),
              ),
              border: InputBorder.none,
              isDense: true,
            ),
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

/// 分组卡片
///
/// 背景为 [AppleColors.groupedBackground]，卡片为 [AppleColors.secondarySystemGroupedBackground]，
/// 对齐 iOS/macOS Settings 默认配色。卡片内使用简单全宽分割线分隔行。
class _SectionCard extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Color? iconColor;
  final List<Widget> children;
  final bool isDesktop;

  const _SectionCard({
    required this.title,
    required this.children,
    required this.isDesktop,
    this.icon,
    this.iconColor,
  });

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
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 24,
                    color: iconColor ?? AppleColors.secondaryLabel(brightness),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  title,
                  style: TextStyle(
                    fontSize: AppleSizes.body(isDesktop),
                    fontWeight: FontWeight.w600,
                    color: AppleColors.secondaryLabel(brightness),
                  ),
                ),
              ],
            ),
          ),
          Material(
            color: AppleColors.secondarySystemGroupedBackground(brightness),
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: _insertDividers(context, children)),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _insertDividers(BuildContext context, List<Widget> children) {
    if (children.length <= 1) return children;
    final brightness = Theme.of(context).brightness;
    final result = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      result.add(children[i]);
      if (i < children.length - 1) {
        // AnimatedSize 内部已包含分割线，不再额外添加
        if (children[i] is AnimatedSize) {
          continue;
        }
        // 分割线由卡片内边距控制左右边距
        result.add(
          Divider(
            height: 0.5,
            thickness: 0.5,
            color: AppleColors.separator(brightness),
          ),
        );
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
