import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 以完整适配视口的画面为 1 倍。位移相对视口中心，单位为逻辑像素。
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
    final fitted = applyBoxFit(BoxFit.contain, image, viewport).destination;
    // 短边留白时保持居中，长边最多移动到照片边缘。
    final dx = math.max(0.0, (fitted.width * zoom - viewport.width) / 2);
    final dy = math.max(0.0, (fitted.height * zoom - viewport.height) / 2);
    return (zoom: zoom, offset: Offset(offset.dx.clamp(-dx, dx), offset.dy.clamp(-dy, dy)));
  }

  ImagePose transform(ImagePose from, double zoom, Offset start, Offset end) {
    final center = viewport.center(Offset.zero);
    final point = (start - center - from.offset) / from.zoom;
    return constrain(zoom, end - center - point * zoom.clamp(1.0, maxZoom));
  }
}
