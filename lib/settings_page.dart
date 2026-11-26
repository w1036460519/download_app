import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter, HapticFeedback;

import 'utils/app_colors.dart';
import 'components/proxy_settings.dart';
import 'components/tracker_settings.dart';
import 'engine/engine_config.dart';
import 'settings_manager.dart';

/// Cupertino 分组设置表单，不依赖 Glass 或 Material 组件。
class SettingsBody extends StatefulWidget {
  const SettingsBody({super.key, this.scrollPadding = EdgeInsets.zero});

  final EdgeInsets scrollPadding;

  @override
  State<SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<SettingsBody> {
  final SettingsManager _settings = SettingsManager.instance;
  final EngineConfig _engine = EngineConfig.instance;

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
                      additionalInfo: Text(switch (_settings.themeMode) {
                        AppThemeMode.system => '跟随系统',
                        AppThemeMode.light => '浅色',
                        AppThemeMode.dark => '深色',
                      }),
                      trailing: const CupertinoListTileChevron(),
                      onTap: _chooseTheme,
                    ),
                  ]),
                  _section('下载', [
                    CupertinoListTile(
                      title: const Text('同时下载数'),
                      additionalInfo: Text('${_engine.maxConcurrentDownloads}'),
                      trailing: const CupertinoListTileChevron(),
                      onTap: _chooseConcurrentDownloads,
                    ),
                    CupertinoListTile(
                      title: const Text('下载限速'),
                      additionalInfo: Text(
                        _engine.downloadRateLimitKbps == 0 ? '不限速' : '${_engine.downloadRateLimitKbps} KB/s',
                      ),
                      trailing: const CupertinoListTileChevron(),
                      onTap: _chooseDownloadRateLimit,
                    ),
                    if (_settings.isDesktop)
                      CupertinoListTile(
                        title: const Text('下载位置'),
                        subtitle: Text(_settings.effectiveDownloadPath, maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: _settings.supportsFolderSelection ? const CupertinoListTileChevron() : null,
                        onTap: _settings.supportsFolderSelection ? _pickFolder : null,
                      ),
                    if (_settings.isMobile)
                      _toggle(
                        '允许移动网络下载',
                        _settings.mobileNetworkEnabled ?? false,
                        (v) => _settings.mobileNetworkEnabled = v,
                      ),
                  ], footer: '同时下载数为 1–10。'),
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
                      additionalInfo: Text('${_engine.seedRatioLimit.toStringAsFixed(0)} 倍'),
                    ),
                  ]),
                  _section('代理', [
                    CupertinoListTile(
                      title: const Text('代理类型'),
                      additionalInfo: Text(_engine.btProxyType.label),
                      trailing: const CupertinoListTileChevron(),
                      onTap: () =>
                          Navigator.of(context)
                              .push<void>(CupertinoPageRoute<void>(builder: (_) => ProxySettings(engine: _engine))),
                    ),
                  ]),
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
    trailing: CupertinoSwitch(value: value, activeTrackColor: AppColors(context).action, onChanged: onChanged),
  );

  Future<void> _chooseDownloadRateLimit() async {
    var input = _engine.downloadRateLimitKbps.toString();
    final result = await showCupertinoDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final limit = int.tryParse(input);
          final valid = limit != null && limit >= 0 && limit <= EngineConfig.maxDownloadRateKbps;
          return CupertinoAlertDialog(
            title: const Text('下载限速'),
            content: Column(
              children: [
                const Text('仅用于 BT 下载。单位为 KB/s，输入 0 表示不限速。'),
                CupertinoTextFormFieldRow(
                  initialValue: input,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) => setDialogState(() => input = value),
                ),
                if (limit != null && limit > EngineConfig.maxDownloadRateKbps)
                  Text('最大 ${EngineConfig.maxDownloadRateKbps} KB/s'),
              ],
            ),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              CupertinoDialogAction(
                onPressed: valid ? () => Navigator.pop(context, limit) : null,
                child: const Text('完成'),
              ),
            ],
          );
        },
      ),
    );
    if (result != null && mounted) _engine.downloadRateLimitKbps = result;
  }

  Future<void> _chooseConcurrentDownloads() async {
    FocusScope.of(context).unfocus();
    var selected = _engine.maxConcurrentDownloads.clamp(1, 10);
    final controller = FixedExtentScrollController(initialItem: selected - 1);
    try {
      final result = await showCupertinoModalPopup<int>(
        context: context,
        builder: (context) => Container(
          color: AppColors(context).elevatedSurface,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    CupertinoButton(
                      foregroundColor: AppColors(context).label,
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        Navigator.pop(context);
                      },
                      child: Text('取消', style: TextStyle(color: AppColors(context).label)),
                    ),
                    const Expanded(
                      child: Center(
                        child: Text('同时下载数', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    CupertinoButton(onPressed: () => Navigator.pop(context, selected), child: const Text('完成')),
                  ],
                ),
                SizedBox(
                  height: 216,
                  child: CupertinoPicker(
                    scrollController: controller,
                    itemExtent: MediaQuery.textScalerOf(context).scale(36),
                    onSelectedItemChanged: (index) => selected = index + 1,
                    children: [for (var count = 1; count <= 10; count++) Center(child: Text('$count'))],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (result != null && mounted) _engine.maxConcurrentDownloads = result;
    } finally {
      controller.dispose();
    }
  }

  Future<void> _chooseTheme() async {
    final mode = await showCupertinoModalPopup<AppThemeMode>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('主题'),
        actions: [
          for (final mode in AppThemeMode.values)
            CupertinoActionSheetAction(
              isDefaultAction: mode == _settings.themeMode,
              onPressed: () => Navigator.pop(context, mode),
              child: Text(switch (mode) {
                AppThemeMode.system => '跟随系统',
                AppThemeMode.light => '浅色',
                AppThemeMode.dark => '深色',
              }),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () {
            HapticFeedback.mediumImpact();
            Navigator.pop(context);
          },
          child: Text('取消', style: TextStyle(color: AppColors(context).label)),
        ),
      ),
    );
    if (mode != null && mounted) _settings.themeMode = mode;
  }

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
  const SettingsPage({super.key, this.embedded = false, this.bottomBar});

  final GlassTabBar? bottomBar;

  /// 主导航已占据底部空间，嵌入时不再重复预留底部安全区。
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    if (bottomBar case final GlassTabBar tabs) {
      const appBar = GlassAppBar(title: Text('设置'));
      final safeArea = MediaQuery.paddingOf(context);
      return GlassScaffold(
        backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
        appBar: appBar,
        bottomBar: tabs,
        body: SettingsBody(
          scrollPadding: EdgeInsets.only(
            top: safeArea.top + appBar.preferredSize.height,
            bottom: safeArea.bottom + tabs.preferredSize.height,
          ),
        ),
      );
    }
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      navigationBar: CupertinoNavigationBar(
        middle: const Text('设置'),
        backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
        automaticBackgroundVisibility: false,
      ),
      child: SafeArea(bottom: !embedded, child: const SettingsBody()),
    );
  }
}
