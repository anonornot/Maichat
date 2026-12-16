import 'package:flutter/material.dart';

/// Shapes the WhatsApp bubble with the signature asymmetric "tail".
///
/// The tail is a small quadratic-curve beak on the top-outer corner and
/// only appears on the FIRST bubble of a consecutive run (the earlier bubbles
/// in a run are plain rounded rectangles, which is what gives WhatsApp its
/// grouped-bubble look).
class WaBubbleShape extends ShapeBorder {
  const WaBubbleShape({
    required this.fromMe,
    required this.showTail,
    this.radius = 12,
    this.tailWidth = 8,
    this.tailHeight = 8,
  });

  final bool fromMe;
  final bool showTail;
  final double radius;

  /// Horizontal extent of the beak outside the rounded body.
  final double tailWidth;

  /// Vertical extent of the beak below the rounded body.
  final double tailHeight;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.only(
    left: fromMe ? 0 : tailWidth,
    right: fromMe ? tailWidth : 0,
    top: 2,
    bottom: 2,
  );

  @override
  ShapeBorder scale(double t) => WaBubbleShape(
    fromMe: fromMe,
    showTail: showTail,
    radius: radius * t,
    tailWidth: tailWidth * t,
    tailHeight: tailHeight * t,
  );

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final body = Rect.fromLTWH(
      fromMe ? rect.left : rect.left + tailWidth,
      rect.top,
      rect.width - tailWidth,
      rect.height,
    );
    final r = Radius.circular(radius);
    final path = Path()
      ..addRRect(
        RRect.fromLTRBAndCorners(
          body.left,
          body.top,
          body.right,
          body.bottom,
          topLeft: fromMe || !showTail ? r : Radius.zero,
          topRight: !fromMe || !showTail ? r : Radius.zero,
          bottomLeft: r,
          bottomRight: r,
        ),
      );
    if (showTail) {
      final corner = fromMe ? body.topRight : body.topLeft;
      final dx = fromMe ? tailWidth : -tailWidth;
      final tail = Path()
        ..moveTo(corner.dx, corner.dy)
        ..relativeLineTo(dx, 0)
        ..relativeQuadraticBezierTo(0, tailHeight * .25, -dx, tailHeight * 1.25)
        ..close();
      return Path.combine(PathOperation.union, path, tail);
    }
    return path;
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
}
