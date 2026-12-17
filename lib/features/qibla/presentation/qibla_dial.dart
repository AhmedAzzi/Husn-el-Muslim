import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Graduated Qibla compass dial. Pure widget — no sensors, no location:
/// the screen feeds it [headingDeg] (device, 0–360) and [bearingDeg]
/// (Qibla, 0–360) and it renders a rotating compass face with a Kaaba
/// marker glued to the bearing, a fixed needle on top and a center
/// readout. Extracted so it is widget-testable without hardware.
class QiblaDial extends StatelessWidget {
  final double? headingDeg;
  final double? bearingDeg;
  final double? turnDeg;
  final bool aligned;
  final String northLabel;
  final bool isDark;
  final double size;

  const QiblaDial({
    super.key,
    required this.headingDeg,
    required this.bearingDeg,
    required this.turnDeg,
    required this.aligned,
    required this.northLabel,
    required this.isDark,
    this.size = 280,
  });

  @override
  Widget build(BuildContext context) {
    final ring = aligned ? const Color(0xFF22C55E) : const Color(0xFFC2A36B);
    final face = isDark ? const Color(0xFF1A1A24) : Colors.white;
    final ink = isDark ? Colors.white : Colors.black87;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: face,
        border: Border.all(color: ring, width: 3),
        boxShadow: [
          if (aligned)
            BoxShadow(
              color: const Color(0xFF22C55E).withValues(alpha: 0.45),
              blurRadius: 24,
              spreadRadius: 2,
            ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Rotating compass face: ticks, degrees, N and the Kaaba marker
          // stay glued to their true bearings while the phone turns.
          Transform.rotate(
            angle: -((headingDeg ?? 0) * pi / 180),
            child: CustomPaint(
              size: Size.square(size - 24),
              painter: _DialPainter(
                northLabel: northLabel,
                bearingDeg: bearingDeg ?? 0,
                tick: isDark ? Colors.white38 : Colors.black38,
                number: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ),
          // Fixed needle: the phone's forward direction. Turns green with
          // the ring the moment the Qibla sits straight ahead.
          Positioned(
            top: 10,
            child: CustomPaint(
              size: const Size(24, 30),
              painter: _NeedlePainter(
                aligned
                    ? const Color(0xFF22C55E)
                    : const Color(0xFFD64463),
              ),
            ),
          ),
          // Center readout: live heading + turn arrow (or check).
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                headingDeg == null ? '…' : '${headingDeg!.toStringAsFixed(0)}°',
                style: TextStyle(
                  fontFamily: 'Amiri',
                  fontSize: 30,
                  fontWeight: FontWeight.bold,
                  color: ink,
                ),
              ),
              const SizedBox(height: 2),
              if (aligned)
                const Icon(
                  Icons.check_circle_rounded,
                  size: 34,
                  color: Color(0xFF22C55E),
                )
              else if (turnDeg != null)
                Transform.rotate(
                  angle: turnDeg! * pi / 180,
                  child: const Icon(
                    Icons.arrow_upward_rounded,
                    size: 32,
                    color: Color(0xFFD64463),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Compass face: degree ticks, numbers every 30°, gold N at 0° and a
/// Kaaba marker (black cube, gold band) glued to [bearingDeg].
class _DialPainter extends CustomPainter {
  final String northLabel;
  final double bearingDeg;
  final Color tick;
  final Color number;

  _DialPainter({
    required this.northLabel,
    required this.bearingDeg,
    required this.tick,
    required this.number,
  });

  Offset _at(Offset c, double deg, double radius) {
    final a = (deg - 90) * pi / 180;
    return c + Offset(cos(a) * radius, sin(a) * radius);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final tickPaint = Paint()
      ..color = tick
      ..strokeCap = StrokeCap.round;

    for (var d = 0; d < 360; d += 5) {
      final isCardinal = d % 90 == 0;
      final isMajor = d % 15 == 0;
      final len = isCardinal ? 15.0 : (isMajor ? 10.0 : 5.0);
      tickPaint
        ..color = isCardinal ? const Color(0xFFC2A36B) : tick
        ..strokeWidth = isCardinal ? 3.5 : (isMajor ? 2.2 : 1.2);
      canvas.drawLine(_at(c, d.toDouble(), r - 2), _at(c, d.toDouble(), r - 2 - len), tickPaint);
    }

    // Degree numbers every 30° (0° shows the N letter instead).
    for (var d = 30; d < 360; d += 30) {
      final tp = TextPainter(
        text: TextSpan(
          text: '$d',
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 12,
            color: number,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final p = _at(c, d.toDouble(), r - 32);
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }

    // North letter at the top of the dial.
    final nTp = TextPainter(
      text: TextSpan(
        text: northLabel,
        style: const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 22,
          fontWeight: FontWeight.bold,
          color: Color(0xFFC2A36B),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final nPos = _at(c, 0, r - 32);
    nTp.paint(canvas, nPos - Offset(nTp.width / 2, nTp.height / 2));

    // Kaaba marker on the bearing: black cube with a gold band.
    const cube = 22.0;
    final kPos = _at(c, bearingDeg, r - 32);
    final cubeRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: kPos, width: cube, height: cube),
      const Radius.circular(4),
    );
    canvas.drawRRect(cubeRect, Paint()..color = Colors.black);
    canvas.drawRect(
      Rect.fromCenter(center: kPos + const Offset(0, -4), width: cube, height: 5),
      Paint()..color = const Color(0xFFC9A227),
    );
    canvas.drawRRect(
      cubeRect,
      Paint()
        ..color = const Color(0xFFC9A227)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _DialPainter old) {
    return old.bearingDeg != bearingDeg ||
        old.northLabel != northLabel ||
        old.tick != tick ||
        old.number != number;
  }
}

/// Small fixed triangle pointing up (the phone's forward direction).
class _NeedlePainter extends CustomPainter {
  final Color color;
  _NeedlePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, 2)
      ..lineTo(size.width - 2, size.height - 2)
      ..lineTo(size.width / 2, size.height - 9)
      ..lineTo(2, size.height - 2)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _NeedlePainter old) => old.color != color;
}
