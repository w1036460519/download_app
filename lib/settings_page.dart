import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/common/text_styles.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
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
  late TextEditingController _maxConcurrentController;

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
    _maxConcurrentController = TextEditingController(text: _engine.maxConcurrentDownloads.toString());
  }

  @override
  void dispose() {
    _proxyHostController.dispose();
    _proxyPortController.dispose();
    _proxyUsernameController.dispose();
    _proxyPasswordController.dispose();
    _downloadLimitController.dispose();
    _uploadLimitController.dispose();
    _maxConcurrentController.dispose();
    super.dispose();
  }

  /// 根据平台类型返回统一的行高
  ///
  /// - Desktop (PC): 32 pt
  /// - Tablet/Mobile (iPad/Mobile): 36 pt
  double _platformRowHeight(BuildContext context) {
    final screenType = ScreenTypeProvider.of(context);
    return screenType == ScreenType.expanded ? 32.0 : 40.0;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _engine,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: _settings,
          builder: (context, child) {
            return Container(child: _buildScrollContent());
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

  Widget _buildFormSection({Widget? header, required List<Widget> children}) {
    return CupertinoFormSection.insetGrouped(
      backgroundColor: CupertinoColors.transparent,
      decoration: BoxDecoration(
        color: CupertinoColors.tertiarySystemBackground.resolveFrom(context),
        borderRadius: BorderRadius.circular(8),
      ),
      header: header,
      children: children,
    );
  }

  Widget _buildFormRow({Widget? prefix, required Widget child}) {
    return CupertinoFormRow(prefix: prefix, child: child);
  }

  Widget _buildAppearanceSection() {
    final brightness = Theme.of(context).brightness;
    final screenType = ScreenBreakpoints.typeOf(MediaQuery.sizeOf(context).width);
    TextStyle textStyle = AppTextStyles.body(brightness, screenType);
    return _buildFormSection(
      header: const Text('外观'),
      children: [
        _buildFormRow(
          prefix: const Text('主题风格'),
          child: SizedBox(
            height: _platformRowHeight(context),
            width: 220,
            child: GlassSegmentedControl(
              segments: const [
                GlassSegment(label: '系统'),
                GlassSegment(label: '浅色'),
                GlassSegment(label: '深色'),
              ],
              selectedIndex: _settings.themeMode.index,
              onSegmentSelected: (index) {
                setState(() => _settings.themeMode = AppThemeMode.values[index]);
              },

              // 选中背景
              indicatorColor: CupertinoTheme.of(context).primaryColor,
              // 未选中轨道色
              backgroundColor: AppColors.unActive(brightness),
              // 选文字样式
              selectedTextStyle: TextStyle(
                fontSize: textStyle.fontSize,
                fontWeight: textStyle.fontWeight,
                color: CupertinoTheme.of(context).primaryContrastingColor,
              ),
              // 未选中文字样式
              unselectedTextStyle: textStyle,
              height: _platformRowHeight(context),
              useOwnLayer: true,
              padding: const EdgeInsets.all(0),
            ),
          ),
        ),
      ],
    );
  }

  // ========== 传输设置 ==========

  Widget _buildTransferSection() {
    final brightness = Theme.of(context).brightness;
    final screenType = ScreenBreakpoints.typeOf(MediaQuery.sizeOf(context).width);
    final displayPath = _settings.effectiveDownloadPath;

    final children = <Widget>[
      // 同时下载数
      _buildFormRow(
        prefix: const Text('同时下载数'),
        child: SizedBox(
          height: _platformRowHeight(context),
          width: 200,
          child: CupertinoTextField(
            controller: _maxConcurrentController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textAlign: TextAlign.right,
            placeholder: '1-10',
            cursorColor: CupertinoTheme.of(context).primaryColor,
            decoration: null,
            onChanged: (value) {
              final num = int.tryParse(value);
              if (num == null) return;

              final clamped = num.clamp(1, 10);

              // 同时更新内部值和显示
              setState(() {
                _engine.maxConcurrentDownloads = clamped;
                // 如果输入值超出范围，自动修正显示
                if (num != clamped) {
                  _maxConcurrentController.text = clamped.toString();
                  _maxConcurrentController.selection = TextSelection.collapsed(offset: clamped.toString().length);
                }
              });
            },
          ),
        ),
      ),
      // 下载/上传限速
      _buildFormRow(
        prefix: const Text('下载/上传限速'),
        child: SizedBox(
          height: _platformRowHeight(context),
          child: Align(
            alignment: Alignment.centerRight,
            child: AdaptSwitch(
              value: _engine.speedLimitEnabled,
              onChanged: (v) => setState(() => _engine.speedLimitEnabled = v),
            ),
          ),
        ),
      ),
      // 限速开启时显示输入框
      if (_engine.speedLimitEnabled) ...[
        _buildFormRow(
          prefix: const Text('下载限速'),
          child: SizedBox(
            height: _platformRowHeight(context),
            width: 200,
            child: CupertinoTextField(
              controller: _downloadLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.right,
              placeholder: 'KB/s',
              cursorColor: CupertinoTheme.of(context).primaryColor,
              decoration: null,
              onChanged: (value) => setState(() => _engine.downloadRateLimitKbps = int.tryParse(value) ?? 0),
            ),
          ),
        ),
        _buildFormRow(
          prefix: const Text('上传限速'),
          child: SizedBox(
            height: _platformRowHeight(context),
            width: 200,
            child: CupertinoTextField(
              controller: _uploadLimitController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.right,
              placeholder: 'KB/s',
              cursorColor: CupertinoTheme.of(context).primaryColor,
              decoration: null,
              onChanged: (value) => setState(() => _engine.uploadRateLimitKbps = int.tryParse(value) ?? 0),
            ),
          ),
        ),
      ],
      // 移动网络下载开关（仅移动端）
      if (_settings.isMobile)
        _buildFormRow(
          prefix: const Text('移动网络下载'),
          child: SizedBox(
            height: _platformRowHeight(context),
            child: Align(
              alignment: Alignment.centerRight,
              child: AdaptSwitch(
                value: _settings.mobileNetworkEnabled ?? false,
                onChanged: (v) => setState(() => _settings.mobileNetworkEnabled = v),
              ),
            ),
          ),
        ),
      // 下载路径（仅桌面端宽屏显示）
      if (_settings.isDesktop && screenType == ScreenType.expanded)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pickFolder,
          child: _buildFormRow(
            prefix: const Text('下载路径'),
            child: SizedBox(
              height: _platformRowHeight(context),
              child: Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Tooltip(
                        message: displayPath,
                        child: Text(
                          displayPath,
                          style: TextStyle(color: CupertinoColors.secondaryLabel.resolveFrom(context)),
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
                        size: AppSizes.title3(screenType),
                        color: AppColors.label(brightness),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ];

    return _buildFormSection(header: const Text('传输设置'), children: children);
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
    return _buildFormSection(
      header: const Text('BT 做种'),
      children: [
        _buildFormRow(
          prefix: const Text('分享'),
          child: SizedBox(
            height: _platformRowHeight(context),
            child: Align(
              alignment: Alignment.centerRight,
              child: AdaptSwitch(
                value: _engine.seedingEnabled,
                onChanged: (v) => setState(() => _engine.seedingEnabled = v),
              ),
            ),
          ),
        ),
        if (_engine.seedingEnabled)
          _buildFormRow(
            prefix: const Text('分享上限'),
            child: SizedBox(
              height: _platformRowHeight(context),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text('3 倍', style: TextStyle(color: CupertinoColors.secondaryLabel.resolveFrom(context))),
              ),
            ),
          ),
      ],
    );
  }

  // ========== 通知 ==========

  Widget _buildNotificationSection() {
    return _buildFormSection(
      header: const Text('通知'),
      children: [
        _buildFormRow(
          prefix: const Text('任务完成提示'),
          child: SizedBox(
            height: _platformRowHeight(context),
            child: Align(
              alignment: Alignment.centerRight,
              child: AdaptSwitch(
                value: _settings.notifyOnComplete,
                onChanged: (v) => setState(() => _settings.notifyOnComplete = v),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ========== 代理 ==========

  Widget _buildProxySection() {
    return _buildFormSection(
      header: const Text('代理设置'),
      children: [
        // 代理开关
        _buildFormRow(
          prefix: const Text('代理'),
          child: SizedBox(
            height: _platformRowHeight(context),
            child: Align(
              alignment: Alignment.centerRight,
              child: AdaptSwitch(
                value: _engine.proxyEnabled,
                onChanged: (v) => setState(() => _engine.proxyEnabled = v),
              ),
            ),
          ),
        ),
        // 代理开启后显示配置行
        if (_engine.proxyEnabled) ...[
          _buildFormRow(
            prefix: const Text('服务器'),
            child: SizedBox(
              height: _platformRowHeight(context),
              width: 200,
              child: CupertinoTextField(
                controller: _proxyHostController,
                textAlign: TextAlign.right,
                placeholder: '代理服务器地址',
                cursorColor: CupertinoTheme.of(context).primaryColor,
                decoration: null,
                onChanged: (value) => _engine.proxyHost = value,
              ),
            ),
          ),
          _buildFormRow(
            prefix: const Text('端口'),
            child: SizedBox(
              height: _platformRowHeight(context),
              width: 200,
              child: CupertinoTextField(
                controller: _proxyPortController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.right,
                placeholder: '1-65535',
                cursorColor: CupertinoTheme.of(context).primaryColor,
                decoration: null,
                onChanged: (value) {
                  final port = int.tryParse(value) ?? 0;
                  _engine.proxyPort = port.clamp(0, 65535);
                },
              ),
            ),
          ),
          // 认证开关
          _buildFormRow(
            prefix: const Text('认证'),
            child: SizedBox(
              height: _platformRowHeight(context),
              child: Align(
                alignment: Alignment.centerRight,
                child: AdaptSwitch(
                  value: _engine.proxyAuthEnabled,
                  onChanged: (v) => setState(() => _engine.proxyAuthEnabled = v),
                ),
              ),
            ),
          ),
          // 认证开启后显示用户名/密码
          if (_engine.proxyAuthEnabled) ...[
            _buildFormRow(
              prefix: const Text('用户名'),
              child: SizedBox(
                height: _platformRowHeight(context),
                width: 200,
                child: CupertinoTextField(
                  controller: _proxyUsernameController,
                  textAlign: TextAlign.right,
                  placeholder: '代理认证用户名',
                  cursorColor: CupertinoTheme.of(context).primaryColor,
                  decoration: null,
                  onChanged: (value) => _engine.proxyUsername = value,
                ),
              ),
            ),
            _buildFormRow(
              prefix: const Text('密码'),
              child: SizedBox(
                height: _platformRowHeight(context),
                width: 200,
                child: CupertinoTextField(
                  controller: _proxyPasswordController,
                  obscureText: true,
                  textAlign: TextAlign.right,
                  placeholder: '代理认证密码',
                  cursorColor: CupertinoTheme.of(context).primaryColor,
                  decoration: null,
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
    final brightness = CupertinoTheme.of(context).brightness ?? Brightness.light;
    final screenType = ScreenBreakpoints.typeOf(MediaQuery.of(context).size.width);
    final headlineTS = AppTextStyles.headline(brightness, screenType);
    final isMobile = ResponsiveValue.isMobile(context);
    return GlassScaffold(
      backgroundColor: CupertinoColors.secondarySystemBackground.resolveFrom(context),
      appBar: isMobile
          ? GlassAppBar(
              title: Text('设置', style: headlineTS),
              leading: GlassButton(
                icon: Icon(CupertinoIcons.back, color: headlineTS.color),
                style: GlassButtonStyle.prominent,
                width: 44,
                height: 44,
                onTap: () => Navigator.pop(context),
              ),
            )
          : null,
      extendBody: false,
      body: const SettingsBody(),
    );
  }
}
