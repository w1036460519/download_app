import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/tracker_settings.dart';
import 'engine/engine_config.dart';
import 'settings_manager.dart';
import 'utils/app_colors.dart';

/// 分组设置表单。
class SettingsBody extends StatefulWidget {
  const SettingsBody({super.key, this.scrollPadding = EdgeInsets.zero, this.keyboardInset = 0});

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
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  _section('外观', [
                    CupertinoListTile(
                      title: const Text('主题'),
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
                  if (_settings.isDesktop || _settings.isMobile)
                    _section('下载', [
                      if (_settings.isDesktop)
                        CupertinoListTile(
                          title: const Text('下载位置'),
                          subtitle: Text(_settings.effectiveDownloadPath, maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: _settings.supportsFolderSelection ? const CupertinoListTileChevron() : null,
                          onTap: _settings.supportsFolderSelection ? _pickFolder : null,
                        ),
                      if (_settings.isMobile)
                        _toggle(
                          '允许使用移动网络',
                          _settings.mobileNetworkEnabled ?? false,
                          (v) => _settings.mobileNetworkEnabled = v,
                        ),
                    ]),
                  _section('BT', [
                    CupertinoListTile(
                      title: const Text('Tracker'),
                      additionalInfo: Text('${_engine.trackers.length} 个'),
                      trailing: const CupertinoListTileChevron(),
                      onTap: () =>
                          Navigator.of(context)
                              .push<void>(CupertinoPageRoute<void>(builder: (_) => TrackerSettings(engine: _engine))),
                    ),
                    CupertinoListTile(
                      title: const Text('分享倍率'),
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
                    _toggle('启用代理', _proxyOn, _toggleProxy),
                    if (_proxyOn) ...[
                      CupertinoListTile(
                        title: const Text('代理类型'),
                        trailing: SizedBox(
                          width: 148,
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
                      _proxyField('用户名', _proxyUsername, placeholder: '用户名'),
                      _proxyField('密码', _proxyPassword, placeholder: '密码', secret: true),
                    ],
                    if (_proxyHasChanges)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          CupertinoButton(onPressed: _cancelProxyEdit, child: const Text('取消')),
                          CupertinoButton(onPressed: _saveProxy, child: const Text('保存')),
                        ],
                      ),
                  ], footer: _proxyError),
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
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: AppColors(context).secondary),
    ),
    footer: footer == null ? null : Text(footer, style: TextStyle(fontSize: 13, color: AppColors(context).secondary)),
    backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
    decoration: BoxDecoration(
      color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
      borderRadius: BorderRadius.circular(14),
    ),
    separatorColor: AppColors(context).separator,
    children: children,
  );

  Widget _toggle(String title, bool value, ValueChanged<bool> onChanged) => CupertinoListTile(
    title: Text(title),
    trailing: GlassSwitch(
      value: value,
      activeColor: AppColors(context).action,
      semanticLabel: title,
      onChanged: onChanged,
    ),
  );

  Widget _menu<T>(
    String title,
    T selected,
    List<T> options,
    String Function(T) label,
    ValueChanged<T> onChanged, {
    Widget Function(T)? icon,
  }) => GlassPullDownButton(
    icon: icon?.call(selected) ?? const Icon(CupertinoIcons.chevron_down),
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
  }) => CupertinoTextFormFieldRow(
    prefix: Text(title),
    placeholder: placeholder,
    controller: controller,
    textAlign: TextAlign.end,
    autocorrect: false,
    enableSuggestions: false,
    obscureText: secret,
    keyboardType: number && !_settings.isIOS ? TextInputType.number : TextInputType.text,
    textInputAction: TextInputAction.done,
    onChanged: (_) => setState(() => _proxyError = null),
    inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
  );

  Future<void> _pickFolder() async {
    try {
      final bool changed = await _settings.selectDownloadFolder();
      if (changed && mounted && _engine.apply() != 0) throw StateError('下载目录下发失败');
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
    const appBar = GlassAppBar(title: Text('设置'));
    final safeArea = MediaQuery.paddingOf(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final tabs = keyboardInset > 0 ? null : bottomBar;
    return GlassScaffold(
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      appBar: appBar,
      bottomBar: tabs,
      resizeToAvoidBottomInset: true,
      body: SettingsBody(
        keyboardInset: keyboardInset,
        scrollPadding: EdgeInsets.only(
          top: safeArea.top + appBar.preferredSize.height,
          bottom: safeArea.bottom + (tabs?.preferredSize.height ?? 0),
        ),
      ),
    );
  }
}
