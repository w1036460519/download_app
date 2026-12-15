import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/tracker_settings.dart';
import 'engine/engine_config.dart';
import 'settings_manager.dart';
import 'utils/app_colors.dart';

/// 分组设置表单。
class SettingsBody extends StatefulWidget {
  const SettingsBody({super.key, this.mobile = false, this.scrollPadding = EdgeInsets.zero, this.keyboardInset = 0});

  final bool mobile;
  final EdgeInsets scrollPadding;
  final double keyboardInset;

  @override
  State<SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<SettingsBody> {
  final SettingsManager _settings = SettingsManager.instance;
  final EngineConfig _engine = EngineConfig.instance;

  late BtProxyType _proxyType;
  late bool _proxyOn;
  late final TextEditingController _proxyHost;
  late final TextEditingController _proxyPort;
  late final TextEditingController _proxyUsername;
  late final TextEditingController _proxyPassword;
  String? _proxyError;

  String get _savedProxyPort => _engine.proxyPort > 0 ? '${_engine.proxyPort}' : '';

  bool get _proxyHasChanges =>
      (_proxyOn ? _proxyType : BtProxyType.none) != _engine.btProxyType ||
      _proxyOn &&
          (_proxyHost.text != _engine.proxyHost ||
              _proxyPort.text != _savedProxyPort ||
              _proxyUsername.text != _engine.proxyUsername ||
              _proxyPassword.text != _engine.proxyPassword);

  @override
  void initState() {
    super.initState();
    _proxyOn = _engine.btProxyType != BtProxyType.none;
    _proxyType = _proxyOn ? _engine.btProxyType : BtProxyType.http;
    _proxyHost = TextEditingController(text: _engine.proxyHost);
    _proxyPort = TextEditingController(text: _savedProxyPort);
    _proxyUsername = TextEditingController(text: _engine.proxyUsername);
    _proxyPassword = TextEditingController(text: _engine.proxyPassword);
  }

  @override
  void didUpdateWidget(covariant SettingsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_proxyOn || widget.keyboardInset <= oldWidget.keyboardInset) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.keyboardInset == 0) return;
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused != null && focused.mounted) {
        Scrollable.ensureVisible(focused, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      }
    });
  }

  @override
  void dispose() {
    _proxyHost.dispose();
    _proxyPort.dispose();
    _proxyUsername.dispose();
    _proxyPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_engine, _settings]),
    builder: (context, _) => ColoredBox(
      color: CupertinoColors.systemBackground.resolveFrom(context),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: widget.scrollPadding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.mobile ? double.infinity : 720),
              child: Column(
                children: [
                  _section('外观', [
                    _tile(
                      '主题',
                      badge: (CupertinoIcons.circle_lefthalf_fill, CupertinoColors.systemIndigo),
                      wrapControl: true,
                      trailing: _menu(
                        '主题',
                        _settings.themeMode,
                        AppThemeMode.values,
                        (mode) => switch (mode) {
                          AppThemeMode.system => '跟随系统',
                          AppThemeMode.light => '浅色',
                          AppThemeMode.dark => '深色',
                        },
                        (mode) => _settings.themeMode = mode,
                        icon: (mode) => Icon(
                          switch (mode) {
                            AppThemeMode.system => CupertinoIcons.device_desktop,
                            AppThemeMode.light => CupertinoIcons.sun_max,
                            AppThemeMode.dark => CupertinoIcons.moon,
                          },
                          size: 18,
                          color: AppColors(context).label,
                        ),
                      ),
                    ),
                  ]),
                  if (widget.mobile || _settings.isDesktop)
                    _section('下载', [
                      if (widget.mobile)
                        _toggle(
                          '允许使用移动网络',
                          _settings.mobileNetworkEnabled ?? false,
                          (v) => _settings.mobileNetworkEnabled = v,
                          badge: (CupertinoIcons.antenna_radiowaves_left_right, CupertinoColors.systemGreen),
                        )
                      else
                        CupertinoListTile(
                          title: const Text('下载位置'),
                          subtitle: Text(_settings.effectiveDownloadPath, maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: _settings.supportsFolderSelection ? const CupertinoListTileChevron() : null,
                          onTap: _settings.supportsFolderSelection ? _pickFolder : null,
                        ),
                    ]),
                  _section('BT', [
                    _tile(
                      'Tracker',
                      badge: (CupertinoIcons.globe, CupertinoColors.systemBlue),
                      detail: '${_engine.trackers.length} 个',
                      trailing: widget.mobile
                          ? Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors(context).secondary)
                          : const CupertinoListTileChevron(),
                      onTap: () => Navigator.of(context).push<void>(
                        CupertinoPageRoute<void>(
                          builder: (_) => TrackerSettings(engine: _engine, mobile: widget.mobile),
                        ),
                      ),
                    ),
                    _tile(
                      '分享倍率',
                      badge: (CupertinoIcons.arrow_up_arrow_down, CupertinoColors.systemOrange),
                      wrapControl: true,
                      trailing: _menu(
                        '分享倍率',
                        _engine.seedRatioLimit,
                        const [3, 4, 5, 6, 7, 8, 9, 10],
                        (ratio) => '$ratio 倍',
                        (ratio) => _engine.seedRatioLimit = ratio,
                      ),
                    ),
                  ]),
                  _section('代理', [
                    _toggle(
                      '启用代理',
                      _proxyOn,
                      _toggleProxy,
                      badge: (CupertinoIcons.lock_shield_fill, CupertinoColors.systemPurple),
                    ),
                    if (_proxyOn) ...[
                      _tile(
                        '代理类型',
                        wrapControl: true,
                        trailing: SizedBox(
                          // 为两个等宽选项预留足够空间，放大字号时仍显示完整的 SOCKS5。
                          width: widget.mobile ? MediaQuery.textScalerOf(context).scale(14) * 11 : 148,
                          child: GlassSegmentedControl(
                            segments: const [
                              GlassSegment(label: 'HTTP'),
                              GlassSegment(label: 'SOCKS5'),
                            ],
                            selectedIndex: _proxyType == BtProxyType.http ? 0 : 1,
                            onSegmentSelected: (index) => setState(() {
                              _proxyType = index == 0 ? BtProxyType.http : BtProxyType.socks5;
                              _proxyError = null;
                            }),
                          ),
                        ),
                      ),
                      _proxyField('服务器', _proxyHost, placeholder: '127.0.0.1'),
                      _proxyField('端口', _proxyPort, placeholder: '80', number: true),
                      _proxyField('用户名', _proxyUsername, placeholder: widget.mobile ? '选填' : '用户名'),
                      _proxyField('密码', _proxyPassword, placeholder: widget.mobile ? '选填' : '密码', secret: true),
                    ],
                    if (!widget.mobile && _proxyHasChanges)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          CupertinoButton(onPressed: _cancelProxyEdit, child: const Text('取消')),
                          CupertinoButton(onPressed: _saveProxy, child: const Text('保存')),
                        ],
                      ),
                  ], footer: _proxyError),
                  if (widget.mobile && _proxyHasChanges) _mobileProxyActions(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _section(String title, List<Widget> children, {String? footer}) {
    final colors = AppColors(context);
    if (widget.mobile) {
      // 让分组与任务、文件列表共用页面底色。标题和列表行各自提供 16 点侧边距。
      return GlassGroupedSection(
        surfaceStyle: GlassSurfaceStyle.solid,
        color: CupertinoColors.systemBackground.resolveFrom(context),
        margin: const EdgeInsets.symmetric(vertical: 10),
        dividerIndent: 64,
        header: Text(
          title,
          style: TextStyle(color: colors.secondary, fontSize: 14, fontWeight: FontWeight.w500),
        ),
        footer: footer == null
            ? null
            : Semantics(liveRegion: true, child: Text(footer, style: colors.editorCaption(error: true))),
        children: children,
      );
    }
    return CupertinoListSection.insetGrouped(
      header: Text(
        title,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: colors.secondary),
      ),
      footer: footer == null ? null : Text(footer, style: TextStyle(fontSize: 13, color: colors.secondary)),
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      decoration: BoxDecoration(
        color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
        borderRadius: BorderRadius.circular(14),
      ),
      separatorColor: colors.separator,
      children: children,
    );
  }

  Widget _tile(
    String title, {
    (IconData, Color)? badge,
    String? detail,
    bool wrapControl = false,
    required Widget trailing,
    VoidCallback? onTap,
  }) {
    if (!widget.mobile) {
      return CupertinoListTile(
        title: Text(title),
        additionalInfo: detail == null ? null : Text(detail),
        trailing: trailing,
        onTap: onTap,
      );
    }
    final colors = AppColors(context);
    final label = Text(title, style: colors.itemNameStyle);
    if (detail != null) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Text(detail, style: colors.itemNameStyle.copyWith(color: colors.secondary)),
          trailing,
        ],
      );
    }
    return GlassListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: badge == null
          ? null
          : Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: CupertinoDynamicColor.resolve(badge.$2, context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(badge.$1, size: 22, color: CupertinoColors.white),
            ),
      // 窄屏或大字号下让菜单整块换行，避免把短标题挤成竖排。
      title: wrapControl
          ? SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [label, trailing],
              ),
            )
          : label,
      trailing: wrapControl ? null : trailing,
      onTap: onTap,
    );
  }

  Widget _toggle(String title, bool value, ValueChanged<bool> onChanged, {required (IconData, Color) badge}) => _tile(
    title,
    badge: badge,
    trailing: GlassSwitch(
      value: value,
      activeColor: AppColors(context).action,
      semanticLabel: title,
      onChanged: onChanged,
    ),
  );

  Widget _mobileProxyActions() {
    final colors = AppColors(context);
    const shape = LiquidRoundedRectangle(borderRadius: 23);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: GlassButton.custom(
              surfaceStyle: GlassSurfaceStyle.solid,
              height: 46,
              shape: shape,
              onTap: _cancelProxyEdit,
              child: Text('取消', style: TextStyle(fontSize: 16, color: colors.label)),
            ),
          ),
          Expanded(
            child: GlassButton.custom(
              surfaceStyle: GlassSurfaceStyle.solid,
              height: 46,
              shape: shape,
              style: GlassButtonStyle.prominent,
              tintColor: colors.filledAction,
              onTap: _saveProxy,
              child: Text(
                '保存',
                style: TextStyle(color: colors.onFilledAction, fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu<T>(
    String title,
    T selected,
    List<T> options,
    String Function(T) label,
    ValueChanged<T> onChanged, {
    Widget Function(T)? icon,
  }) => GlassPullDownButton(
    icon: widget.mobile
        ? const Icon(CupertinoIcons.chevron_down, size: 14)
        : icon?.call(selected) ?? const Icon(CupertinoIcons.chevron_down),
    label: label(selected),
    semanticLabel: '$title，${label(selected)}',
    buttonHeight: 36,
    items: [
      for (final option in options)
        GlassMenuItem(
          title: label(option),
          icon: icon?.call(option),
          isSelected: option == selected,
          onTap: () => onChanged(option),
        ),
    ],
  );

  void _toggleProxy(bool enabled) {
    setState(() {
      _proxyOn = enabled;
      _proxyError = null;
    });
    if (!enabled) FocusScope.of(context).unfocus();
  }

  void _saveProxy() {
    if (!_proxyOn) {
      _engine.saveBtProxy(
        BtProxyType.none,
        _engine.proxyHost,
        _engine.proxyPort,
        _engine.proxyUsername,
        _engine.proxyPassword,
      );
      _cancelProxyEdit();
      return;
    }
    final host = _proxyHost.text.trim();
    final port = int.tryParse(_proxyPort.text);
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      setState(() => _proxyError = '请输入服务器地址和 1–65535 之间的端口');
      return;
    }
    FocusScope.of(context).unfocus();
    if (_proxyHost.text != host) _proxyHost.text = host;
    if (_proxyPort.text != '$port') _proxyPort.text = '$port';
    setState(() => _proxyError = null);
    _engine.saveBtProxy(_proxyType, host, port, _proxyUsername.text, _proxyPassword.text);
  }

  void _cancelProxyEdit() {
    FocusScope.of(context).unfocus();
    _proxyHost.text = _engine.proxyHost;
    _proxyPort.text = _savedProxyPort;
    _proxyUsername.text = _engine.proxyUsername;
    _proxyPassword.text = _engine.proxyPassword;
    setState(() {
      _proxyOn = _engine.btProxyType != BtProxyType.none;
      _proxyType = _proxyOn ? _engine.btProxyType : BtProxyType.http;
      _proxyError = null;
    });
  }

  Widget _proxyField(
    String title,
    TextEditingController controller, {
    required String placeholder,
    bool number = false,
    bool secret = false,
  }) {
    final keyboardType = number && !_settings.isIOS ? TextInputType.number : TextInputType.text;
    final formatters = number ? [FilteringTextInputFormatter.digitsOnly] : null;
    void onChanged(String _) {
      if (_proxyError != null) setState(() => _proxyError = null);
    }

    if (widget.mobile) {
      final colors = AppColors(context);
      return GlassTextField(
        controller: controller,
        prefixIcon: SizedBox(
          width: MediaQuery.textScalerOf(context).scale(48),
          child: Text(title, style: colors.itemNameStyle),
        ),
        placeholder: placeholder,
        placeholderStyle: TextStyle(color: colors.secondary, fontSize: 15),
        textStyle: TextStyle(color: colors.label, fontSize: 15),
        color: CupertinoColors.transparent,
        minHeight: 48,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: secret,
        keyboardType: keyboardType,
        textInputAction: secret ? TextInputAction.done : TextInputAction.next,
        onChanged: onChanged,
        inputFormatters: formatters,
      );
    }
    return CupertinoTextFormFieldRow(
      prefix: Text(title),
      placeholder: placeholder,
      controller: controller,
      textAlign: TextAlign.end,
      autocorrect: false,
      enableSuggestions: false,
      obscureText: secret,
      keyboardType: keyboardType,
      textInputAction: TextInputAction.done,
      onChanged: onChanged,
      inputFormatters: formatters,
    );
  }

  Future<void> _pickFolder() async {
    try {
      await _settings.selectDownloadFolder();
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
  const SettingsPage({super.key, this.bottomBar});

  final GlassTabBar? bottomBar;

  @override
  Widget build(BuildContext context) {
    const appBar = GlassAppBar(
      centerTitle: false,
      padding: EdgeInsets.symmetric(horizontal: 16),
      surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
      automaticSurfaceVisibility: false,
      title: Text(
        '设置',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
      ),
    );
    final safeArea = MediaQuery.paddingOf(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final tabs = keyboardInset > 0 ? null : bottomBar;
    return GlassScaffold(
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      appBar: appBar,
      bottomBar: tabs,
      resizeToAvoidBottomInset: true,
      body: SettingsBody(
        mobile: true,
        keyboardInset: keyboardInset,
        scrollPadding: EdgeInsets.only(
          top: safeArea.top + appBar.preferredSize.height,
          left: safeArea.left,
          right: safeArea.right,
          bottom: safeArea.bottom + (tabs?.preferredSize.height ?? 0),
        ),
      ),
    );
  }
}
