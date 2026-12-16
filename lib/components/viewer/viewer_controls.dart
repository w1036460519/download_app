part of '../local_image_viewer.dart';

const _ink = Color(0xFFF5F6FA);
const _secondary = Color(0xFFB3B5BF);
const _hairline = Color(0x3DFFFFFF);

extension _ViewerControls on _LocalImageViewerState {
  Widget _button(String label, IconData icon, VoidCallback? action, {double? size}) =>
      _iconButton(label, Icon(icon, size: size ?? 20, color: action == null ? const Color(0x60FFFFFF) : _ink), action);

  Widget _iconButton(String label, Widget icon, VoidCallback? action) {
    const extent = 44.0;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: Size.square(extent),
      onPressed: action,
      child: SizedBox.square(
        dimension: extent,
        child: Center(
          child: Semantics(label: label, child: icon),
        ),
      ),
    );
  }

  // 保留缩略图滚动位置。滑出时立即放行手势，动画结束后停止绘制。
  Widget _slidingBar({required bool top, required bool show, required Widget child}) {
    return IgnorePointer(
      ignoring: !show,
      child: ExcludeSemantics(
        excluding: !show,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: show ? 1.0 : 0.0),
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeInOutCubic,
          child: child,
          builder: (_, value, bar) => Offstage(
            offstage: value == 0,
            child: FractionalTranslation(translation: Offset(0, top ? value - 1 : 1 - value), child: bar),
          ),
        ),
      ),
    );
  }

  Widget _header({required Widget close}) {
    final file = widget.files[_index];
    final size = _dimensions[_index];
    final metadata = [
      if (size != null) '${size.width.round()} × ${size.height.round()}',
      if (file.totalSize > 0) FormatUtil.size(file.totalSize),
      if (_reduced.contains(_index)) '缩小预览',
    ].join('   ·   ');
    final count = Semantics(
      label: '第 ${_index + 1} 张，共 $_count 张',
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          text: '${_index + 1}',
          children: [
            TextSpan(
              text: ' / $_count',
              style: const TextStyle(color: _secondary),
            ),
          ],
        ),
        maxLines: 1,
        style: TextStyle(
          color: _ink,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    final title = LayoutBuilder(
      builder: (_, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: constraints.maxWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              MiddleEllipsisText(
                file.name,
                style: TextStyle(fontSize: 16, color: _ink, fontWeight: FontWeight.w600),
              ),
              if (metadata.isNotEmpty)
                Text(
                  metadata,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _secondary, fontSize: 12),
                ),
            ],
          ),
        ),
      ),
    );
    final actions = <Widget>[
      if (_count > 1)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 76),
          child: FittedBox(fit: BoxFit.scaleDown, child: count),
        ),
      close,
    ];
    return GlassTheme(
      data: GlassThemeData.of(context).copyWith(brightness: Brightness.dark),
      child: GlassAppBar(
        surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
        automaticSurfaceVisibility: false,
        backdropBlurSigma: 20,
        groupBackdrop: true,
        backdropTint: const Color(0xA6000000),
        centerTitle: false,
        toolbarHeight: 60,
        padding: const EdgeInsets.only(left: 20, right: 12),
        title: title,
        actions: actions,
      ),
    );
  }

  Widget _thumbnailStrip() => LayoutBuilder(
    builder: (_, box) {
      final width = math.min(box.maxWidth, math.min(860.0, _count * ThumbnailStrip.itemWidth));
      return Center(
        child: ThumbnailStrip(
          key: const Key('viewer-thumbnails'),
          files: widget.files,
          selected: _index,
          width: width,
          onSelected: _selectPage,
          retries: _retries,
        ),
      );
    },
  );

  Widget _tools() {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: GlassContainer(
        // 悬浮栏使用独立玻璃层，横屏覆盖明亮照片时也保持白色图标的对比度。
        useOwnLayer: true,
        settings: const LiquidGlassSettings(
          bodyMode: GlassBodyMode.clear,
          glassColor: Color(0xD22A2C33),
          thickness: 14,
          blur: 8,
          lightIntensity: .35,
        ),
        shape: LiquidRoundedRectangle(borderRadius: 28),
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_count > 1) ...[
              _button('上一张', CupertinoIcons.chevron_left, _index > 0 ? () => _go(-1) : null),
              Container(width: 1, height: 18, color: _hairline, margin: const EdgeInsets.symmetric(horizontal: 2)),
            ],
            RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _toolbarZoom,
                builder: (_, zoom, _) {
                  final ratio = zoom.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _button('缩小', CupertinoIcons.minus, _ready && zoom > 1 ? () => _stepZoom(-1) : null, size: 18),
                      Semantics(
                        label: '适应窗口',
                        child: CupertinoButton(
                          minimumSize: const Size(54, 44),
                          padding: EdgeInsets.zero,
                          onPressed: _ready ? () => _zoomTo(1) : null,
                          child: SizedBox(
                            width: 54,
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '$ratio×',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: _ink,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _button(
                        '放大',
                        CupertinoIcons.plus,
                        _ready && zoom < ImageViewport.maxZoom ? () => _stepZoom(1) : null,
                        size: 18,
                      ),
                    ],
                  );
                },
              ),
            ),
            Container(width: 1, height: 18, color: _hairline, margin: const EdgeInsets.symmetric(horizontal: 2)),
            _button('逆时针旋转 90°', CupertinoIcons.rotate_left, _ready ? _rotate : null, size: 22),
            if (_count > 1) ...[
              Container(width: 1, height: 18, color: _hairline, margin: const EdgeInsets.symmetric(horizontal: 2)),
              _button('下一张', CupertinoIcons.chevron_right, _index + 1 < _count ? () => _go(1) : null),
            ],
          ],
        ),
      ),
    );
  }

  Widget _failure(int i, String error) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          const Icon(CupertinoIcons.photo, size: 42, color: _secondary),
          const Text(
            '无法预览图片',
            style: TextStyle(fontSize: 18, color: _ink, fontWeight: FontWeight.w600),
          ),
          Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: _secondary),
          ),
          CupertinoButton(
            onPressed: () => _retry(i),
            child: const Text('重试', style: TextStyle(color: CupertinoColors.systemBlue)),
          ),
        ],
      ),
    ),
  );
}
