import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/bt_traffic_panel.dart';
import 'components/discovery_settings.dart';
import 'components/device_settings.dart';
import 'components/middle_ellipsis_text.dart';
import 'components/tracker_settings.dart';
import 'engine/download_engine_binding.dart' show DownloadEngineBinding, NetworkPolicyState;
import 'engine/engine_config.dart';
import 'pages/desktop/feedback.dart';
import 'pages/desktop/desktop_drawer.dart';
import 'pages/desktop/name_tooltip.dart';
import 'settings_manager.dart';
import 'utils/app_colors.dart';

part 'pages/desktop/settings.dart';

const _limits = [0, 128 * 1024, 256 * 1024, 512 * 1024, 1048576, 2097152, 5242880, 10485760, 20971520];
String _limitLabel(int value) => switch (value) {
  -2 => '未读取',
  -1 => '已阻止',
  0 => '不限',
  _ when value % 1048576 == 0 => '${value ~/ 1048576} MiB/s',
  _ when value % 1024 == 0 => '${value ~/ 1024} KiB/s',
  _ => '$value B/s',
};
String _ratioLabel(int ratio) => switch (ratio) {
  -1 => '关闭',
  0 => '不限',
  _ => '$ratio 倍',
};
const _ratios = [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

/// 分组设置表单。
class SettingsBody extends StatefulWidget {
  const SettingsBody({super.key, this.mobile = false, this.scrollPadding = EdgeInsets.zero});

  final bool mobile;
  final EdgeInsets scrollPadding;

  @override
  State<SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<SettingsBody> {
  final SettingsManager _settings = SettingsManager.instance;
  final EngineConfig _engine = EngineConfig.instance;

  int get _ratio => _engine.seedingEnabled ? _engine.seedRatioLimit : -1;
  String? get _networkMessage {
    if (kIsWeb) return null;
    final disabled = _settings.networkDisabled;
    final status = switch (DownloadEngineBinding.networkState.value) {
      NetworkPolicyState.idle => null,
      NetworkPolicyState.pending => disabled ? '正在确认禁网状态…' : '正在确认网络设置…',
      NetworkPolicyState.confirmed => disabled ? '下载引擎已禁网' : null,
      NetworkPolicyState.mismatch => disabled ? '禁网尚未生效，仍可能产生流量。正在重试。' : '网络设置尚未生效，正在重试。',
      NetworkPolicyState.unknown => disabled ? '暂时无法确认禁网，仍可能产生流量。正在重试。' : '暂时无法确认网络设置，正在重试。',
    };
    if (!_settings.networkSaveFailed) return status;
    return [?status, '网络偏好保存失败，未放宽本次联网权限。重启后请重新检查设置。'].join('\n');
  }

  bool get _networkError =>
      _settings.networkSaveFailed ||
      switch (DownloadEngineBinding.networkState.value) {
        NetworkPolicyState.mismatch || NetworkPolicyState.unknown => true,
        _ => false,
      };

  String get _nodeStatus {
    if (_engine.invalidNodes) return '配置无效';
    if (_engine.nodesPending) return '重启生效';
    if (_engine.inboundUnavailable) return '监听失败';
    return _engine.nodes.count == 0 && !_engine.nodes.hasInbound ? '未设置' : '已设置';
  }

  Future<void> _update(Future<void> Function() apply) async {
    try {
      await apply();
    } catch (_) {
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('设置未完成'),
          content: const Text('请检查下载服务及当前任务状态。'),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
        ),
      );
    }
  }

  void _changeRatio(int ratio) =>
      _update(() => _engine.saveSharing(ratio: ratio < 0 ? _engine.seedRatioLimit : ratio, enabled: ratio >= 0));

  String _downloadCountLabel(int value) => '$value 项';
  void _changeDownloads(int value) => _update(() => _engine.saveMaxConcurrentDownloads(value));

  String _limitTitle(bool upload) => upload ? '上传限速' : '下载限速';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_engine, _engine.inbound, _settings, DownloadEngineBinding.networkState]),
    builder: (context, _) => !widget.mobile
        ? _desktopSettings(context)
        : ColoredBox(
            color: AppColors(context).page,
            child: SingleChildScrollView(
              padding: widget.scrollPadding,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                children: [
                  _section('外观', [
                    _tile(
                      '主题',
                      badge: (CupertinoIcons.circle_lefthalf_fill, CupertinoColors.systemIndigo),
                      wrapControl: true,
                      trailing: SizedBox(
                        width: 144,
                        child: GlassPalettePicker<AppThemeMode>(
                          style: GlassPaletteStyle.palette,
                          rowHeight: 44,
                          value: _settings.themeMode,
                          onChanged: (mode) => _settings.themeMode = mode,
                          options: const [
                            GlassPaletteOption.icon(
                              value: AppThemeMode.system,
                              icon: CupertinoIcons.device_desktop,
                              semanticLabel: '跟随系统',
                            ),
                            GlassPaletteOption.icon(
                              value: AppThemeMode.light,
                              icon: CupertinoIcons.sun_max,
                              semanticLabel: '浅色',
                            ),
                            GlassPaletteOption.icon(
                              value: AppThemeMode.dark,
                              icon: CupertinoIcons.moon,
                              semanticLabel: '深色',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ]),
                  _section(
                    '下载',
                    [
                      if (!kIsWeb)
                        _toggle(
                          '禁止下载引擎联网',
                          _settings.networkDisabled,
                          (v) => _settings.networkDisabled = v,
                          badge: (CupertinoIcons.wifi_slash, CupertinoColors.systemRed),
                        ),
                      _toggle(
                        '允许使用移动网络',
                        _settings.mobileNetworkEnabled ?? false,
                        (v) => _settings.mobileNetworkEnabled = v,
                        badge: (CupertinoIcons.antenna_radiowaves_left_right, CupertinoColors.systemGreen),
                      ),
                    ],
                    footer: _networkMessage,
                    error: _networkError,
                  ),
                  _section('设备互联', [
                    _tile(
                      '配对与远程任务',
                      badge: (CupertinoIcons.link, CupertinoColors.systemBlue),
                      trailing: Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors(context).secondary),
                      onTap: () => DeviceSettings.open(context),
                    ),
                  ]),
                  _section('BT 和 ED2K', [
                    _tile(
                      'Tracker',
                      badge: (CupertinoIcons.globe, CupertinoColors.systemBlue),
                      detail: '${_engine.trackers.length} 个',
                      trailing: Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors(context).secondary),
                      onTap: () => Navigator.of(context).push<void>(
                        CupertinoPageRoute<void>(builder: (_) => TrackerSettings(engine: _engine, mobile: true)),
                      ),
                    ),
                    _tile(
                      'P2P 节点',
                      badge: (CupertinoIcons.link, CupertinoColors.systemTeal),
                      detail: _nodeStatus,
                      wrapControl: true,
                      trailing: Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors(context).secondary),
                      onTap: () => Navigator.of(context).push<void>(
                        CupertinoPageRoute<void>(builder: (_) => DiscoverySettings(engine: _engine, mobile: true)),
                      ),
                    ),
                    _tile(
                      '分享倍率',
                      badge: (CupertinoIcons.arrow_up_arrow_down, CupertinoColors.systemOrange),
                      wrapControl: true,
                      trailing: _menu('分享倍率', _ratio, _ratios, _ratioLabel, _changeRatio),
                    ),
                  ]),
                  _section('共享限速', [
                    _tile(
                      '同时下载数',
                      badge: (CupertinoIcons.arrow_down_circle, CupertinoColors.systemBlue),
                      wrapControl: true,
                      trailing: _menu(
                        '同时下载数',
                        _engine.maxConcurrentDownloads,
                        EngineConfig.downloadChoices,
                        _downloadCountLabel,
                        _changeDownloads,
                      ),
                    ),
                    for (final upload in [false, true])
                      _tile(
                        _limitTitle(upload),
                        badge: (
                          upload ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down,
                          CupertinoColors.systemPurple,
                        ),
                        wrapControl: true,
                        trailing: _menu(
                          _limitTitle(upload),
                          _engine.limit(upload) ?? -2,
                          _limits,
                          _limitLabel,
                          (value) => _update(() => _engine.saveLimit(upload, value)),
                        ),
                      ),
                  ], footer: 'HTTP、BT 和 ED2K 共享带宽。当前内核暂不支持代理。'),
                  if (!kIsWeb && DownloadEngineBinding.btTraffic.value != null)
                    _section('本次 BT 网络流量', [
                      const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: BtTrafficPanel()),
                    ]),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
  );

  Widget _section(String title, List<Widget> children, {String? footer, bool error = false}) {
    final colors = AppColors(context);
    // 让分组与任务、文件列表共用页面底色。标题和列表行各自提供 16 点侧边距。
    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      color: AppColors(context).page,
      margin: const EdgeInsets.symmetric(vertical: 10),
      dividerIndent: 64,
      header: Text(
        title,
        style: TextStyle(color: colors.secondary, fontSize: 14, fontWeight: FontWeight.w500),
      ),
      footer: footer == null
          ? null
          : Semantics(
              liveRegion: error,
              child: Text(footer, style: colors.editorCaption(error: error)),
            ),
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

  Widget _menu<T>(String title, T selected, List<T> options, String Function(T) label, ValueChanged<T> onChanged) =>
      GlassPullDownButton(
        icon: const Icon(CupertinoIcons.chevron_down, size: 14),
        label: label(selected),
        semanticLabel: '$title，${label(selected)}',
        buttonHeight: 36,
        items: [
          for (final option in options)
            GlassMenuItem(title: label(option), isSelected: option == selected, onTap: () => onChanged(option)),
        ],
      );

  Future<void> _pickFolder() async {
    try {
      await _settings.selectDownloadFolder();
    } catch (error) {
      if (!mounted) return;
      if (!widget.mobile) {
        desktopError(context, '无法选择下载位置', error);
        return;
      }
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
      backgroundColor: AppColors(context).page,
      appBar: appBar,
      bottomBar: tabs,
      resizeToAvoidBottomInset: true,
      body: SettingsBody(
        mobile: true,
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
