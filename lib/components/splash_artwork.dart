import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// 以中心为原点，320 × 320 的画布容纳飞入轨迹，最终图标占中央 120 × 120。
class SplashArtwork extends CustomPainter {
  const SplashArtwork(this.progress, {required this.isDesktop});

  final double progress;
  final bool isDesktop;

  // 每组从相对的两个方向飞入，后两组接续已空出的轨道。
  static const _waves = [
    (_FileType.photo, _FileType.video),
    (_FileType.music, _FileType.document),
    (_FileType.sheet, _FileType.archive),
    (_FileType.code, _FileType.chart),
    (_FileType.audio, _FileType.package),
    (_FileType.book, _FileType.presentation),
  ];
  static const _gatherEnd = .76;
  static const _flight = .38;
  static final _spacing = (_gatherEnd - _flight) / (_waves.length - 1);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 320);
    final open = const Interval(.70, .93, curve: Curves.easeInOutCubic).transform(progress);
    final pulse = const Interval(.68, .99).transform(progress);
    final energy = pulse == 1 ? 0.0 : math.sin(math.pi * pulse);
    final glowStrength =
        const Interval(.27, .75, curve: Curves.easeInOut).transform(progress) *
        (1 - const Interval(.86, .99, curve: Curves.easeOut).transform(progress));
    if (glowStrength > 0) {
      const glow = RadialGradient(colors: [Color(0x55FFAB32), Color(0x00FFAB32)]);
      canvas.drawCircle(
        Offset.zero,
        112,
        Paint()
          ..shader = glow.createShader(const Rect.fromLTRB(-112, -112, 112, 112))
          ..color = Color.fromRGBO(255, 255, 255, glowStrength),
      );
    }

    // 设备边框展开成为文件夹背板，下载箭头沿用同一条路径。
    canvas.save();
    final squeeze = math.sin(math.pi * open);
    canvas.scale(1 + .09 * energy - .12 * squeeze);
    _drawDevice(canvas, open);
    canvas.restore();

    if (progress < _gatherEnd) {
      for (final (i, (first, second)) in _waves.indexed) {
        _drawFile(canvas, first, i, 1);
        _drawFile(canvas, second, i, -1);
      }
    }
    if (progress > .81 && progress < .99) _sparkles(canvas);
    canvas.restore();
  }

  void _drawFile(Canvas canvas, _FileType file, int wave, double side) {
    final start = wave * _spacing;
    final enter = wave < 4 ? wave * .034 : start - .04;
    if (progress <= enter || progress >= start + _flight) return;
    final appear = Interval(enter, enter + .115, curve: Curves.easeOutBack).transform(progress);
    final flight = Interval(start, start + _flight, curve: Curves.easeInQuad);
    final travel = flight.transform(progress);
    final angle = wave * math.pi / 4 - 1.95;
    final radius = (wave.isEven ? 131.0 : 121.0) * side;
    Offset position(double time) {
      final u = flight.transform(time);
      return Offset.fromDirection(angle + .95 * time + u, radius * (1 - u));
    }

    // 采样前 115 ms 的真实轨迹，速度越快，渐隐的尾迹越长。
    final p = position(progress);
    if (travel > 0) {
      final length = math.min(progress - enter, .077);
      final tail = Path()..moveTo(p.dx, p.dy);
      for (var j = 1; j <= 6; ++j) {
        final point = position(progress - length * (j / 6));
        tail.lineTo(point.dx, point.dy);
      }
      final end = position(progress - length);
      final fade = const Interval(0, .25).transform(travel) * (1 - const Interval(.72, 1).transform(travel));
      canvas.drawPath(
        tail,
        _stroke(file.color, 3.5)
          ..shader = ui.Gradient.linear(p, end, [file.color.withValues(alpha: .68 * fade), file.color.withAlpha(0)]),
      );
      canvas.drawCircle(end, 1.8 * fade, Paint()..color = file.color.withValues(alpha: .55 * fade));
    }

    // 外圈保留文件类型细节，到设备边缘再收拢为小点。
    final shrink = const Interval(.40, .98, curve: Curves.easeInOut).transform(travel);
    if (shrink == 1) return;
    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate((wave.isEven ? -.24 : .18) * side + .58 * travel);
    canvas.scale(appear * (1.06 - .15 * travel) * (1 - shrink));
    file.draw(canvas);
    canvas.restore();
  }

  void _drawDevice(Canvas canvas, double open) {
    double mix(double a, double b) => ui.lerpDouble(a, b, open)!;
    final w = mix(isDesktop ? 42 : 23, 49);
    final h = mix(isDesktop ? 27 : 38, 43);
    final r = mix(isDesktop ? 7 : 11, 15);
    final top = -h + 11 * open;
    final back = Path()
      ..moveTo(-w, -h + r)
      ..quadraticBezierTo(-w, -h, -w + r, -h)
      ..lineTo(-8, -h)
      ..cubicTo(1, -h, -1, top, 9, top)
      ..lineTo(w - r, top)
      ..quadraticBezierTo(w, top, w, top + r)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(-w + r, h)
      ..quadraticBezierTo(-w, h, -w, h - r)
      ..close();
    canvas.drawShadow(back, const Color(0x88572F17), 7, false);
    canvas.drawPath(back, _fill(back.getBounds(), const Color(0xFFFFB546), const Color(0xFFE66300)));

    final display = 1 - const Interval(.36, .88, curve: Curves.easeInOut).transform(open);
    if (display > 0) {
      final screen = Rect.fromLTRB(-w + 4, top + 4, w - 4, h - 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(screen, Radius.circular(r - 3)),
        _fill(screen, const Color(0xFFFFFFFF), const Color(0xFFFFE8C2))..color = Color.fromRGBO(255, 255, 255, display),
      );
      final accent = Paint()..color = const Color(0xFFFF981F).withValues(alpha: display);
      final detail = isDesktop
          ? Rect.fromCenter(center: Offset(0, h + 2 - 10 * open), width: 98 * (1 - open), height: 6)
          : Rect.fromCenter(center: Offset(0, top + 8), width: 14 * (1 - open), height: 4);
      canvas.drawRRect(RRect.fromRectAndRadius(detail, const Radius.circular(4)), accent);
    }

    if (open > 0) {
      // 云朵从袋口升起，底部始终藏在前盖后面。
      final pop = const Interval(_gatherEnd, .95, curve: Curves.easeOutBack).transform(progress);
      canvas.save();
      canvas.translate(0, 26 * (1 - pop));
      canvas.scale(open);
      final cloud = Path()
        ..moveTo(-37, 7)
        ..cubicTo(-47, -9, -38, -29, -20, -27)
        ..cubicTo(-12, -51, 19, -52, 26, -29)
        ..cubicTo(44, -28, 47, -10, 38, 7)
        ..close();
      canvas.drawShadow(cloud, const Color(0x665B2A0D), 3, false);
      canvas.drawPath(cloud, _fill(cloud.getBounds(), const Color(0xFFFFFFFF), const Color(0xFFFFE4BC)));
      canvas.restore();
    }

    final lip = mix(h, -12);
    final front = Path()
      ..moveTo(-w, lip + 14 * open)
      ..quadraticBezierTo(-w, lip, -w + 14 * open, lip)
      ..lineTo(w - 10 * open, lip - 6 * open)
      ..quadraticBezierTo(w + 7 * open, lip - 7 * open, w + 3 * open, lip + 10 * open)
      ..lineTo(w - 2 * open, h - 13 * open)
      ..quadraticBezierTo(w - 4 * open, h, w - 17 * open, h)
      ..lineTo(-w + 16 * open, h + 3 * open)
      ..quadraticBezierTo(-w, h + 3 * open, -w, h - 12 * open)
      ..close();
    if (open > 0) {
      canvas.drawShadow(front, const Color(0x78582A06), 4, false);
      canvas.drawPath(front, _fill(front.getBounds(), const Color(0xFFFFAC26), const Color(0xFFFF6300)));
      canvas.drawPath(
        front,
        _fill(front.getBounds(), const Color(0xAAFFEFBB), const Color(0x00FFFFFF))
          ..style = PaintingStyle.stroke
          ..strokeWidth = open * 1.4,
      );
    }
    // 前盖升起时，沿袋口把橙色箭头逐渐切换成白色浮雕。
    final drop = const Interval(_gatherEnd, .96, curve: Curves.easeOutBack).transform(progress);
    final x = 2 * drop;
    final y = 16 * drop;
    final arm = mix(9, 12);
    final arrow = Path()
      ..moveTo(x, y - arm)
      ..lineTo(x, y + arm)
      ..moveTo(x - arm, y)
      ..lineTo(x, y + arm)
      ..lineTo(x + arm, y);
    final weight = mix(6.5, 10);
    canvas.drawPath(arrow, _stroke(const Color(0xFFFB8206), weight));
    if (open > 0) {
      canvas.clipPath(front);
      canvas.drawPath(arrow.shift(const Offset(0, 2)), _stroke(const Color(0x55AA3900), weight));
      canvas.drawPath(arrow, _stroke(const Color(0xFFFFFBF4), weight));
    }
  }

  void _sparkles(Canvas canvas) {
    final u = const Interval(.81, .99).transform(progress);
    final star = Path()
      ..moveTo(0, -1)
      ..quadraticBezierTo(.1, -.1, 1, 0)
      ..quadraticBezierTo(.1, .1, 0, 1)
      ..quadraticBezierTo(-.1, .1, -1, 0)
      ..quadraticBezierTo(-.1, -.1, 0, -1)
      ..close();
    for (final (angle, size) in [(-2.6, 6.0), (-.8, 8.0), (.5, 4.0), (2.35, 4.0)]) {
      final p = Offset.fromDirection(angle, 54 + 30 * Curves.easeOut.transform(u));
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.scale(size * math.sin(math.pi * u));
      canvas.drawPath(star, Paint()..color = const Color(0xFFFFB42D));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(SplashArtwork oldDelegate) =>
      progress != oldDelegate.progress || isDesktop != oldDelegate.isDesktop;
}

Paint _fill(Rect rect, Color top, Color bottom) => Paint()
  ..shader = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [top, bottom],
  ).createShader(rect);

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

enum _FileType {
  photo(0xFF078CEB),
  music(0xFFEB3867),
  sheet(0xFF0EAF77),
  code(0xFF6161E8),
  video(0xFF9D47E0),
  document(0xFF237AED),
  archive(0xFFF98B0D),
  chart(0xFF05A9AE),
  audio(0xFFFF505D),
  package(0xFF6056E5),
  book(0xFF04AFA2),
  presentation(0xFFF99506);

  const _FileType(this.argb);
  final int argb;
  Color get color => Color(argb);

  static final _paper = Path()
    ..moveTo(-13, -11)
    ..quadraticBezierTo(-13, -16, -8, -16)
    ..lineTo(5, -16)
    ..lineTo(13, -8)
    ..lineTo(13, 11)
    ..quadraticBezierTo(13, 16, 8, 16)
    ..lineTo(-8, 16)
    ..quadraticBezierTo(-13, 16, -13, 11)
    ..close();
  static final _fold = Path()
    ..moveTo(5, -16)
    ..lineTo(5, -11)
    ..quadraticBezierTo(5, -8, 8, -8)
    ..lineTo(13, -8)
    ..close();

  void draw(Canvas canvas) {
    const white = Color(0xFFFFFFFF);
    final ink = Paint()..color = white;
    final pen = _stroke(white, 2);
    canvas.drawShadow(_paper, color.withValues(alpha: .36), 3, false);
    canvas.drawPath(_paper, _fill(_paper.getBounds(), Color.lerp(color, white, .28)!, color));
    canvas.drawPath(_fold, Paint()..color = const Color(0xAAFFFFFF));
    switch (this) {
      case photo:
        canvas.drawCircle(const Offset(-5, -4), 2.2, ink);
        canvas.drawPath(
          Path()
            ..moveTo(-9, 8)
            ..lineTo(-4, 1)
            ..lineTo(-1, 4)
            ..lineTo(4, -3)
            ..lineTo(9, 8)
            ..close(),
          ink,
        );
      case music:
        canvas.drawOval(const Rect.fromLTWH(-8, 4, 7, 5), ink);
        canvas.drawOval(const Rect.fromLTWH(2, 2, 7, 5), ink);
        canvas.drawPath(
          Path()
            ..moveTo(-2, 6)
            ..lineTo(-2, -4)
            ..lineTo(8, -6)
            ..lineTo(8, 4),
          pen,
        );
      case sheet:
        canvas.drawRRect(RRect.fromLTRBR(-8, -5, 8, 9, const Radius.circular(2)), pen);
        canvas.drawPath(
          Path()
            ..moveTo(-8, 0)
            ..lineTo(8, 0)
            ..moveTo(-8, 4.5)
            ..lineTo(8, 4.5)
            ..moveTo(-2, -5)
            ..lineTo(-2, 9),
          pen,
        );
      case code:
        canvas.drawPath(
          Path()
            ..moveTo(-5, -2)
            ..lineTo(-9, 2)
            ..lineTo(-5, 6)
            ..moveTo(5, -2)
            ..lineTo(9, 2)
            ..lineTo(5, 6)
            ..moveTo(-2, 8)
            ..lineTo(2, -4),
          pen,
        );
      case video:
        canvas.drawPath(
          Path()
            ..moveTo(-5, -6)
            ..lineTo(8, 2)
            ..lineTo(-5, 10)
            ..close(),
          ink,
        );
      case document:
        for (final y in [-5.0, -1.0, 3.0, 7.0]) {
          canvas.drawLine(Offset(-7, y), Offset(y == 7 ? 2 : 7, y), pen);
        }
      case archive:
        for (var i = 0; i < 5; i++) {
          canvas.drawRect(Rect.fromLTWH(i.isEven ? -3 : 0, -16 + i * 3, 3, 3), ink);
        }
        canvas.drawRRect(RRect.fromLTRBR(-3, 1, 3, 8, const Radius.circular(2)), pen);
      case chart:
        for (var i = 0; i < 3; i++) {
          canvas.drawLine(Offset(-6 + i * 6, 8), Offset(-6 + i * 6, 3 - i * 4), pen..strokeWidth = 3.5);
        }
      case audio:
        for (final (i, h) in const [2.0, 5.0, 8.0, 4.0, 2.0].indexed) {
          final x = (i - 2) * 4.0;
          canvas.drawLine(Offset(x, 2 - h), Offset(x, 2 + h), pen..strokeWidth = 2.5);
        }
      case package:
        canvas.drawPath(
          Path()
            ..moveTo(0, -7)
            ..lineTo(8, -3)
            ..lineTo(8, 6)
            ..lineTo(0, 10)
            ..lineTo(-8, 6)
            ..lineTo(-8, -3)
            ..close()
            ..moveTo(-8, -3)
            ..lineTo(0, 1)
            ..lineTo(8, -3)
            ..moveTo(0, 1)
            ..lineTo(0, 10),
          pen,
        );
      case book:
        for (final x in [-9.0, 1.0]) {
          canvas.drawRRect(RRect.fromLTRBR(x, -5, x + 8, 8, const Radius.circular(1.5)), ink);
        }
        canvas.drawLine(const Offset(-2, 9), const Offset(2, 9), pen);
      case presentation:
        canvas.drawRRect(RRect.fromLTRBR(-8, -6, 8, 5, const Radius.circular(1)), pen);
        canvas.drawLine(const Offset(0, 5), const Offset(0, 9), pen);
        canvas.drawLine(const Offset(-4, 9), const Offset(4, 9), pen);
        canvas.drawLine(const Offset(-4, -1), const Offset(3, -1), pen);
    }
  }
}
