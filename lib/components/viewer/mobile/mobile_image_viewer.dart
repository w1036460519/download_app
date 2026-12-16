part of '../../local_image_viewer.dart';

extension _MobileViewer on _LocalImageViewerState {
  Widget _mobileViewer() {
    final safe = MediaQuery.paddingOf(context);
    return ViewerSystemBars(
      fullscreen: !_visible,
      child: ColoredBox(
        color: const Color(0xFF050506),
        child: LayoutBuilder(
          builder: (_, constraints) {
            final height = constraints.maxHeight - safe.vertical;
            final show = _visible && constraints.maxHeight > 175;
            // 只有操作栏避开安全区，图片始终按整屏居中。
            return Stack(
              fit: StackFit.expand,
              children: [
                _imageCanvas(),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _slidingBar(
                    top: true,
                    show: show,
                    child: _header(
                      close: GlassIconButton(
                        style: GlassButtonStyle.clear,
                        iconColor: CupertinoColors.white,
                        icon: const Icon(CupertinoIcons.xmark),
                        semanticLabel: '关闭图片',
                        onPressed: _close,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: safe.left + 8,
                  right: safe.right + 8,
                  child: _slidingBar(
                    top: false,
                    show: show,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: safe.bottom + (height < 430 ? 6 : 14)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_count > 1 && height >= 520) ...[_thumbnailStrip(), const SizedBox(height: 12)],
                          _tools(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
