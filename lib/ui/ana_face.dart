import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../companion.dart';
import 'theme.dart';

/// Ana: a marigold blob whose face shows what she is doing.
class AnaFace extends StatefulWidget {
  const AnaFace({
    super.key,
    required this.phase,
    required this.level,
    required this.progress,
  });

  final Phase phase;
  final ValueListenable<double> level;

  /// Ticks once per spoken word, which opens the mouth.
  final ValueListenable<int> progress;

  @override
  State<AnaFace> createState() => _AnaFaceState();
}

class _AnaFaceState extends State<AnaFace> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _pose = _Pose();
  Duration _last = Duration.zero;
  double _nextBlink = 2;
  final _random = math.Random();

  @override
  void initState() {
    super.initState();
    widget.progress.addListener(_onWord);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pose.calm = MediaQuery.disableAnimationsOf(context);
    _run();
  }

  @override
  void didUpdateWidget(AnaFace old) {
    super.didUpdateWidget(old);
    if (old.progress != widget.progress) {
      old.progress.removeListener(_onWord);
      widget.progress.addListener(_onWord);
    }
    if (old.phase != widget.phase && widget.phase == Phase.hearing) {
      _pose.ripples.add(0);
    }
    _run();
  }

  void _run() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _onWord() {
    if (widget.phase == Phase.speaking) _pose.mouth = 1;
  }

  void _tick(Duration elapsed) {
    final dt = math.min(0.05, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    final p = _pose;
    p.time += dt;

    // Every feature eases towards where the phase wants it, so any phase can
    // follow any other without a jump.
    double ease(double from, double to, double speed) =>
        from + (to - from) * (1 - math.exp(-speed * dt));
    final phase = widget.phase;
    final asleep =
        phase == Phase.paused ||
        phase == Phase.needsMicrophone ||
        phase == Phase.failed;
    p.loudness = ease(
      p.loudness,
      phase == Phase.listening || phase == Phase.hearing
          ? math.min(1, math.sqrt(widget.level.value) * 2.2)
          : 0,
      14,
    );
    p.sleep = ease(p.sleep, asleep ? 1 : 0, 5);
    p.thinking = ease(
      p.thinking,
      phase == Phase.thinking || phase == Phase.waking ? 1 : 0,
      9,
    );
    p.attention = ease(p.attention, phase == Phase.hearing ? 1 : 0, 10);
    p.talking = ease(p.talking, phase == Phase.speaking ? 1 : 0, 8);
    p.mouth = ease(p.mouth, 0.15, 7);

    if (p.time > _nextBlink) {
      p.blink = 1;
      _nextBlink = p.time + 2 + _random.nextDouble() * 4;
    }
    p.blink = ease(p.blink, 0, 12);

    if (phase == Phase.hearing &&
        (p.ripples.isEmpty || p.ripples.last > 0.35)) {
      p.ripples.add(0);
    }
    for (var i = 0; i < p.ripples.length; i++) {
      p.ripples[i] += dt / 1.4;
    }
    p.ripples.removeWhere((r) => r >= 1);
    p.changed();

    // Asleep and settled: hold still and save the battery.
    if (asleep && p.sleep > 0.995 && p.ripples.isEmpty) _ticker.stop();
  }

  @override
  void dispose() {
    widget.progress.removeListener(_onWord);
    _ticker.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _FacePainter(_pose, AnaColors.of(context)),
      size: Size.infinite,
    ),
  );
}

class _Pose extends ChangeNotifier {
  double time = 0;
  double loudness = 0;
  double sleep = 0;
  double thinking = 1;
  double attention = 0;
  double talking = 0;
  double mouth = 0;
  double blink = 0;
  bool calm = false;
  final List<double> ripples = [];

  void changed() => notifyListeners();
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.pose, this.colors) : super(repaint: pose);

  final _Pose pose;
  final AnaColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final p = pose;
    final motion = p.calm ? 0.0 : 1.0;
    final unit = size.shortestSide / 2;
    final radius = unit * 0.62;
    final breath = math.sin(p.time * 1.6) * 0.018 * motion;
    final center = size.center(
      Offset(0, unit * (0.06 * p.sleep - 0.02 * p.attention)),
    );

    for (final r in p.ripples) {
      canvas.drawCircle(
        center,
        radius * (1 + r * 0.55 * (p.calm ? 0 : 1)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * 0.035 * (1 - r)
          ..color = AnaColors.coral.withValues(alpha: (1 - r) * 0.8),
      );
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    // Asleep she slumps a little; listening closely she stretches up.
    canvas.scale(
      1 + breath + 0.05 * p.sleep - 0.02 * p.attention,
      1 - breath - 0.07 * p.sleep + 0.03 * p.attention,
    );

    final body = Color.lerp(AnaColors.marigold, colors.tint, p.sleep * 0.75)!;
    final wobble = (0.018 + 0.075 * p.loudness + 0.02 * p.talking) * motion;
    canvas.drawPath(_blob(radius, wobble, p.time), Paint()..color = body);

    _drawFace(canvas, radius, motion);
    canvas.restore();

    if (p.thinking > 0.02) {
      for (var i = 0; i < 3; i++) {
        final angle = p.time * 3.2 * motion + i * 0.45 - math.pi / 2;
        canvas.drawCircle(
          center + Offset.fromDirection(angle, radius * 1.28),
          unit * (0.05 - i * 0.011) * p.thinking,
          Paint()..color = AnaColors.coral,
        );
      }
    }
  }

  static Path _blob(double radius, double wobble, double time) {
    const points = 72;
    final path = Path();
    for (var i = 0; i <= points; i++) {
      final a = i / points * 2 * math.pi;
      final r =
          radius *
          (1 +
              wobble *
                  (math.sin(a * 3 + time * 2.1) +
                      math.sin(a * 5 - time * 2.9) * 0.6 +
                      math.sin(a * 2 + time * 1.3) * 0.8));
      final at = Offset.fromDirection(a, r);
      i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
    }
    return path..close();
  }

  void _drawFace(Canvas canvas, double radius, double motion) {
    final p = pose;
    final ink = Paint()
      ..color = p.sleep > 0.5 ? colors.ink : AnaColors.bottle
      ..strokeCap = StrokeCap.round
      ..strokeWidth = radius * 0.06;
    final line = Paint()
      ..color = ink.color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = radius * 0.06;

    // Eyes drift idly, look up to think, and close to sleep.
    final gaze = Offset(
      math.sin(p.time * 0.7) * 0.03 * motion * (1 - p.sleep) +
          0.08 * p.thinking,
      -0.12 * p.thinking + 0.02 * p.sleep,
    );
    final open = ((1 - p.blink) * (1 - p.sleep)).clamp(0.0, 1.0);
    final eye = radius * (0.1 + 0.025 * p.attention);
    for (final side in const [-1, 1]) {
      final at = Offset(
        radius * (side * 0.3 + gaze.dx),
        radius * (-0.1 + gaze.dy),
      );
      if (open < 0.18) {
        canvas.drawArc(
          Rect.fromCenter(center: at, width: eye * 2.4, height: eye * 1.4),
          0.15,
          math.pi - 0.3,
          false,
          line,
        );
      } else {
        canvas.drawOval(
          Rect.fromCenter(center: at, width: eye * 2, height: eye * 2.7 * open),
          ink,
        );
        canvas.drawCircle(
          at + Offset(eye * 0.3, -eye * 0.55 * open),
          eye * 0.28 * open,
          Paint()..color = Colors.white,
        );
      }
      canvas.drawCircle(
        Offset(radius * side * 0.52, radius * 0.14),
        radius * 0.1,
        Paint()
          ..color = AnaColors.coral.withValues(
            alpha: 0.5 * (1 - p.sleep * 0.7),
          ),
      );
    }

    final mouthAt = Offset(gaze.dx * radius * 0.6, radius * 0.2);
    final gape = p.talking * p.mouth;
    if (gape > 0.06) {
      canvas.drawOval(
        Rect.fromCenter(
          center: mouthAt + Offset(0, radius * 0.04),
          width: radius * (0.24 - 0.04 * gape),
          height: radius * (0.05 + 0.24 * gape),
        ),
        ink,
      );
    } else if (p.thinking > 0.5 || p.attention > 0.5) {
      canvas.drawCircle(mouthAt, radius * 0.045, ink);
    } else {
      canvas.drawArc(
        Rect.fromCenter(
          center: mouthAt - Offset(0, radius * 0.05),
          width: radius * (0.3 - 0.12 * p.sleep),
          height: radius * (0.22 - 0.1 * p.sleep),
        ),
        0.3,
        math.pi - 0.6,
        false,
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.pose != pose || old.colors != colors;
}
