import 'package:flutter/widgets.dart';

/// 以完整适配视口的画面为 1 倍。位移相对画布中心，单位为逻辑像素。
typedef ImagePose = ({double zoom, Offset offset});

class ImageViewport {
  const ImageViewport(this.viewport, this.image);

  static const ImagePose fit = (zoom: 1.0, offset: Offset.zero);
  static const double maxZoom = 8;
  final Size viewport;
  final Size image;

  ImagePose constrain(double zoom, Offset offset) {
    if (zoom <= 1 || image.isEmpty || viewport.isEmpty) return fit;
    zoom = zoom.clamp(1.0, maxZoom);
    final fitted = applyBoxFit(BoxFit.contain, image, viewport).destination * zoom;
    // 只允许沿超出画布的方向平移，留白方向始终居中。
    final dx = ((fitted.width - viewport.width) / 2).clamp(0.0, double.infinity);
    final dy = ((fitted.height - viewport.height) / 2).clamp(0.0, double.infinity);
    return (zoom: zoom, offset: Offset(offset.dx.clamp(-dx, dx), offset.dy.clamp(-dy, dy)));
  }

  ImagePose transform(ImagePose from, double zoom, Offset start, Offset end) {
    final center = viewport.center(Offset.zero);
    final point = (start - center - from.offset) / from.zoom;
    return constrain(zoom, end - center - point * zoom.clamp(1.0, maxZoom));
  }
}
