import 'package:flutter/material.dart';

class ChatWallpaper extends CustomPainter {
  const ChatWallpaper(this.dark);
  final bool dark;
  Color get ink => dark ? const Color(0x0effffff) : const Color(0x19134e36);
  List<Color> get wall => dark
      ? const [Color(0xff0c151c), Color(0xff101a24)]
      : const [Color(0xffefdf98), Color(0xff9acf95), Color(0xff61b395)];
  static const motifs = [
    Icons.rocket_launch_outlined,
    Icons.favorite_border,
    Icons.catching_pokemon,
    Icons.local_florist_outlined,
    Icons.icecream_outlined,
    Icons.nightlight_outlined,
    Icons.pets_outlined,
    Icons.sentiment_satisfied_alt,
    Icons.cloud_outlined,
    Icons.send_outlined,
    Icons.headphones,
    Icons.directions_bike,
    Icons.celebration_outlined,
    Icons.camera_alt_outlined,
    Icons.sailing_outlined,
    Icons.star_border,
    Icons.cruelty_free_outlined,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: wall,
        ).createShader(bounds),
    );
    final dot = Paint()..color = ink;
    canvas.save();
    canvas.clipRect(bounds);
    for (var row = 0; row * 38 < size.height + 20; row++) {
      for (var col = 0; col * 44 < size.width + 20; col++) {
        final seed = row * 31 + col * 13 + row * col * 3;
        final icon = motifs[seed % motifs.length];
        final center = Offset(col * 44.0 + (row.isOdd ? 22 : 0), row * 38.0);
        final glyph = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              color: ink,
              fontSize: 24.0 + seed % 12,
            ),
          ),
        )..layout();
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate((seed % 11 - 5) * .14);
        glyph.paint(canvas, Offset(-glyph.width / 2, -glyph.height / 2));
        glyph.dispose();
        canvas.restore();
        canvas.drawCircle(center + const Offset(21, 7), 1.4, dot);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ChatWallpaper oldDelegate) => dark != oldDelegate.dark;
}
