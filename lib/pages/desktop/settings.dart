part of '../../settings_page.dart';

extension _DesktopSettings on _SettingsBodyState {
  Widget _desktopSettings(BuildContext context) {
    final c = AppColors(context);
    final path = _settings.effectiveDownloadPath;
    final label = c.itemNameStyle.copyWith(fontSize: 14, fontWeight: FontWeight.w600);
    Widget group(String title, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        Text(title, style: label),
        DecoratedBox(
          decoration: BoxDecoration(
            color: CupertinoTheme.brightnessOf(context) == Brightness.dark ? c.surface : c.elevatedSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.separator, width: .5),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GlassBackdropGroup.hoisted(
              backdrop: const SizedBox.shrink(),
              enabled: rows.length > 1,
              overlay: Column(
                children: [
                  for (final (i, row) in rows.indexed) ...[if (i > 0) Container(height: .5, color: c.separator), row],
                ],
              ),
            ),
          ),
        ),
      ],
    );

    Widget setting(IconData icon, String title, Widget control, {Widget? subtitle}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        spacing: 12,
        children: [
          Icon(icon, size: 18, color: c.secondary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(title, style: c.itemNameStyle.copyWith(fontSize: 13)),
                ?subtitle,
              ],
            ),
          ),
          control,
        ],
      ),
    );
    return SizedBox.expand(
      child: ColoredBox(
        color: c.panel,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 20,
                children: [
                  Text('设置', style: c.itemNameStyle.copyWith(fontSize: 21, fontWeight: FontWeight.bold)),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Text('外观', style: label),
                      Row(
                        spacing: 12,
                        children: [
                          for (final mode in AppThemeMode.values)
                            Expanded(
                              child: _ThemeChoice(
                                mode: mode,
                                selected: _settings.themeMode == mode,
                                onTap: () => _settings.themeMode = mode,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  group('下载', [
                    if (!kIsWeb)
                      setting(
                        CupertinoIcons.wifi_slash,
                        '禁止下载引擎联网',
                        GlassSwitch(
                          value: _settings.networkDisabled,
                          activeColor: c.action,
                          semanticLabel: '禁止下载引擎联网',
                          onChanged: (value) => _settings.networkDisabled = value,
                        ),
                        subtitle: _networkMessage == null
                            ? null
                            : Semantics(
                                liveRegion: _networkError,
                                child: Text(_networkMessage!, style: c.editorCaption(error: _networkError)),
                              ),
                      ),
                    setting(
                      CupertinoIcons.folder,
                      '下载位置',
                      _SettingsButton('更改目录', _settings.supportsFolderSelection ? _pickFolder : null),
                      subtitle: path.isEmpty
                          ? Text('系统下载目录', style: c.itemMetadataStyle)
                          : DesktopNameTooltip(
                              message: path,
                              child: MiddleEllipsisText(path, style: c.itemMetadataStyle),
                            ),
                    ),
                  ]),
                  group('设备互联', [
                    setting(
                      CupertinoIcons.link,
                      '配对与远程任务',
                      _SettingsButton('设备列表', () => DeviceSettings.open(context)),
                    ),
                  ]),
                  if (kIsWeb)
                    Text('请在下载设备上修改分享和限速设置', style: c.itemMetadataStyle)
                  else ...[
                    group('BT 和 ED2K', [
                      setting(
                        CupertinoIcons.globe,
                        'Tracker',
                        _SettingsButton(
                          '管理',
                          () => DesktopDrawer.show(
                            context,
                            barrierLabel: '关闭 Tracker 设置',
                            builder: (_) => TrackerSettings(engine: _engine),
                          ),
                        ),
                        subtitle: Text('新建公开磁链使用，已配置 ${_engine.trackers.length} 个地址', style: c.itemMetadataStyle),
                      ),
                      setting(
                        CupertinoIcons.link,
                        'P2P 节点',
                        _SettingsButton(
                          '配置',
                          () => DesktopDrawer.show(
                            context,
                            barrierLabel: '关闭节点设置',
                            builder: (_) => DiscoverySettings(engine: _engine),
                          ),
                        ),
                        subtitle: Text('ED2K、Kad 和 BT DHT · $_nodeStatus', style: c.itemMetadataStyle),
                      ),
                      setting(
                        CupertinoIcons.arrow_up_arrow_down,
                        '分享倍率',
                        _choice(c, _ratio, _ratios, _ratioLabel, _changeRatio),
                        subtitle: Text('达到指定倍率后停止分享，默认不限', style: c.itemMetadataStyle),
                      ),
                    ]),
                    group('共享限速', [
                      setting(
                        CupertinoIcons.arrow_down_circle,
                        '同时下载数',
                        _choice(
                          c,
                          _engine.maxConcurrentDownloads,
                          EngineConfig.downloadChoices,
                          _downloadCountLabel,
                          _changeDownloads,
                        ),
                      ),
                      for (final upload in [false, true])
                        setting(
                          upload ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down,
                          _limitTitle(upload),
                          _choice(
                            c,
                            _engine.limit(upload) ?? -2,
                            _limits,
                            _limitLabel,
                            (value) => _update(() => _engine.saveLimit(upload, value)),
                          ),
                        ),
                    ]),
                    Text('HTTP、BT 和 ED2K 共享带宽。当前内核暂不支持代理。', style: c.itemMetadataStyle),
                    if (DownloadEngineBinding.btTraffic.value != null) group('本次 BT 网络流量', [const BtTrafficPanel()]),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _choice(AppColors c, int selected, List<int> values, String Function(int) label, ValueChanged<int> change) =>
      GlassMenu(
        menuWidth: 128,
        menuBorderRadius: 10,
        itemBorderRadius: 6,
        autoAdjustToScreen: true,
        maxStackHeight: MediaQuery.sizeOf(context).height * .55,
        triggerBuilder: (_, toggle) => _SettingsButton(label(selected), toggle, dropdown: true),
        items: [
          for (final value in values)
            GlassMenuItem(
              title: label(value),
              height: 32,
              titleStyle: TextStyle(color: c.label, fontSize: 13),
              isSelected: value == selected,
              onTap: () => change(value),
            ),
        ],
      );
}

class _SettingsButton extends StatelessWidget {
  const _SettingsButton(this.title, this.action, {this.dropdown = false});
  final String title;
  final VoidCallback? action;
  final bool dropdown;
  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final color = c.label;
    return GlassButton.custom(
      quality: GlassQuality.premium,
      width: dropdown ? 116 : 96,
      height: 30,
      shape: const LiquidRoundedRectangle(borderRadius: 8),
      enabled: action != null,
      onTap: action ?? () {},
      style: GlassButtonStyle.clear,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Text(title, style: TextStyle(fontSize: 13, color: color)),
          if (dropdown) Icon(CupertinoIcons.chevron_down, size: 11, color: color),
        ],
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({required this.mode, required this.selected, required this.onTap});
  final AppThemeMode mode;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    return Semantics(
      selected: selected,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: onTap,
        child: Column(
          spacing: 7,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 76,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: selected ? c.action : c.separator, width: selected ? 2 : 1),
              ),
              padding: const EdgeInsets.all(3),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: CustomPaint(painter: _WindowPreview(mode), child: const SizedBox.expand()),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 5,
              children: [
                if (selected) Icon(CupertinoIcons.check_mark_circled_solid, size: 14, color: c.action),
                Text(
                  mode.description,
                  style: TextStyle(
                    fontSize: 13,
                    color: selected ? c.actionLabel : c.label,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// 用相同的侧栏、列表和进度条示意三种外观，跟随系统使用左右分屏。
class _WindowPreview extends CustomPainter {
  const _WindowPreview(this.mode);
  final AppThemeMode mode;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint();
    void rect(double x, double y, double width, double height, Color color, [double radius = 0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, width, height), Radius.circular(radius)),
        paint..color = color,
      );
    }

    void draw(bool dark) {
      final ink = dark ? const Color(0xFF868B98) : const Color(0xFFB2BAC8);
      final faint = dark ? const Color(0xFF434750) : const Color(0xFFE1E5EE);
      final blue = dark ? const Color(0xFF54A6FF) : const Color(0xFF2681ED);
      rect(0, 0, w, h, dark ? const Color(0xFF24262D) : const Color(0xFFFBFCFF));
      rect(0, 0, w * .26, h, dark ? const Color(0xFF343741) : const Color(0xFFE9EDF6));
      for (final (i, color) in const [Color(0xFFFF7268), Color(0xFFFFBD48), Color(0xFF57C578)].indexed) {
        canvas.drawCircle(Offset(8 + i * 6, 9), 2, paint..color = color);
      }
      rect(5, 20, w * .26 - 10, 10, blue.withValues(alpha: .26), 3);
      rect(9, 24, w * .26 - 18, 2, blue, 1);
      rect(9, 37, w * .26 - 18, 2, ink, 1);
      rect(9, 48, w * .26 - 18, 2, ink, 1);
      rect(w * .32, 9, w * .22, 4, ink, 2);
      rect(w * .77, 6, w * .17, 9, blue, 3);
      for (var i = 0; i < 3; i++) {
        final y = 23.0 + i * 14;
        rect(w * .32, y, 8, 8, blue.withValues(alpha: .65), 2);
        rect(w * .32 + 13, y + 1, w * .28, 2.5, ink, 1);
        rect(w * .32 + 13, y + 6, w * .60 - 13, 2, faint, 1);
        rect(w * .32 + 13, y + 6, w * [.33, .17, .43][i], 2, blue, 1);
      }
    }

    if (mode != AppThemeMode.dark) draw(false);
    canvas.save();
    if (mode == AppThemeMode.system) canvas.clipRect(Rect.fromLTWH(w / 2, 0, w / 2, h));
    if (mode != AppThemeMode.light) draw(true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WindowPreview oldDelegate) => mode != oldDelegate.mode;
}
