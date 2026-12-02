import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:quimisol_movil/core/theme/palette.dart';

/// Escenas animadas de las pantallas de invitado (mismo estilo que el camión
/// de "Hacer pedido": entrada con rebotes y luego un ciclo suave en reposo).
enum GuestScene { perfil, soporte, pedidos, favoritos, notificaciones, carrito }

double _iv(double t, double a, double b, [Curve c = Curves.linear]) =>
    c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

/// Sube y baja una vez entre [a] y [b] (0 → 1 → 0).
double _bump(double t, double a, double b) => math.sin(math.pi * _iv(t, a, b));

const Color _boxColor = Color(0xFFFFB74D);
const Color _boxTape = Color(0xFFE08E2B);
const Color _pink = Color(0xFFFF6B8A);

class GuestSceneArt extends StatefulWidget {
  const GuestSceneArt({
    super.key,
    required this.scene,
    this.active = true,
    this.delay = Duration.zero,
    this.size = 104,
  });

  final GuestScene scene;

  /// false mientras la pantalla no se ve (pestañas del IndexedStack). Al
  /// pasar a true la escena se reproduce desde el inicio.
  final bool active;

  /// Espera antes de empezar (p. ej. mientras sube el bottom sheet).
  final Duration delay;

  final double size;

  @override
  State<GuestSceneArt> createState() => _GuestSceneArtState();
}

class _GuestSceneArtState extends State<GuestSceneArt>
    with TickerProviderStateMixin {
  late final (int, int) _ms = switch (widget.scene) {
    GuestScene.carrito => (1700, 2600),
    GuestScene.pedidos => (1500, 2600),
    GuestScene.favoritos => (1100, 1600),
    GuestScene.notificaciones => (1500, 2800),
    GuestScene.soporte => (1300, 1400),
    GuestScene.perfil => (1500, 3000),
  };

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _ms.$1),
  );
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _ms.$2),
  );

  bool _reducida = false;
  int _corrida = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducida = MediaQuery.of(context).disableAnimations;
    if (_corrida == 0 || reducida != _reducida) {
      _reducida = reducida;
      _play();
    }
  }

  @override
  void didUpdateWidget(covariant GuestSceneArt old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _play();
    if (!widget.active && old.active) _loop.stop();
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    final corrida = ++_corrida;
    _loop
      ..stop()
      ..value = 0;

    if (_reducida) {
      _intro.value = 1;
      return;
    }
    _intro.value = 0;
    if (!widget.active) return;

    try {
      if (widget.delay > Duration.zero) {
        await Future.delayed(widget.delay);
        if (!mounted || corrida != _corrida) return;
      }
      await _intro.forward().orCancel;
      if (!mounted || corrida != _corrida || !widget.active) return;
      _loop.repeat();
    } on TickerCanceled {
      // Se cerró la pantalla a mitad de la animación.
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return AnimatedBuilder(
      animation: Listenable.merge([_intro, _loop]),
      builder: (context, _) {
        final i = _intro.value;
        final l = _loop.value;
        final idle = _loop.isAnimating;
        final breath = idle ? 0.5 + 0.5 * math.sin(2 * math.pi * l) : 0.0;
        final pop = _iv(i, 0, 0.25, Curves.easeOutBack);

        return Transform.scale(
          scale: 0.6 + 0.4 * pop,
          child: Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              color: Palette.button.withValues(alpha: 0.10 + 0.05 * breath),
              shape: BoxShape.circle,
            ),
            child: ClipOval(child: _scene(s, i, l, idle)),
          ),
        );
      },
    );
  }

  Widget _scene(double s, double i, double l, bool idle) {
    switch (widget.scene) {
      case GuestScene.carrito:
        return CustomPaint(
          size: Size.square(s),
          painter: _CartPainter(i: i, l: l, color: Palette.button),
        );
      case GuestScene.pedidos:
        return CustomPaint(
          size: Size.square(s),
          painter: _BagPainter(
            i: i,
            l: l,
            color: Palette.button,
            check: Palette.statsSuccess,
          ),
        );
      case GuestScene.favoritos:
        return _heart(s, i, l, idle);
      case GuestScene.notificaciones:
        return _bell(s, i, l);
      case GuestScene.soporte:
        return _support(s, i, l);
      case GuestScene.perfil:
        return _profile(s, i, l, idle);
    }
  }

  /// Corazón que late (doble latido) con estallido al aparecer y corazoncitos
  /// que suben en reposo.
  Widget _heart(double s, double i, double l, bool idle) {
    final pop = _iv(i, 0, 0.45, Curves.easeOutBack);
    final beat = 1 + 0.13 * _bump(l, 0, 0.14) + 0.08 * _bump(l, 0.2, 0.34);
    return Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(
          size: Size.square(s),
          painter: _HeartFxPainter(i: i, l: l, float: idle),
        ),
        Transform.scale(
          scale: pop * beat,
          child: const Icon(
            Icons.favorite_rounded,
            size: 46,
            color: Palette.button,
          ),
        ),
      ],
    );
  }

  /// Campana que cae, suena (vaivén que se apaga) y vuelve a sonar cada
  /// ciclo, con ondas de sonido y punto de aviso.
  Widget _bell(double s, double i, double l) {
    final drop = _iv(i, 0, 0.35, Curves.easeOutBack);
    final ringT = _iv(i, 0.3, 1);
    final loopT = _iv(l, 0, 0.4);
    final angle = math.sin(ringT * math.pi * 7) * 0.38 * (1 - ringT) +
        math.sin(loopT * math.pi * 6) * 0.28 * (1 - loopT);
    final badge = _iv(i, 0.55, 0.8, Curves.easeOutBack) *
        (1 + 0.18 * _bump(l, 0, 0.2));

    return Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(
          size: Size.square(s),
          painter: _WavesPainter(
            amp: (angle.abs() / 0.3).clamp(0.0, 1.0),
            color: Palette.button,
          ),
        ),
        Transform.translate(
          offset: Offset(0, -s * 0.7 * (1 - drop)),
          child: Transform.rotate(
            angle: angle,
            alignment: const Alignment(0, -0.85),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Stack(
                children: [
                  const Icon(
                    Icons.notifications_none_rounded,
                    size: 48,
                    color: Palette.button,
                  ),
                  Positioned(
                    right: 7,
                    top: 5,
                    child: Transform.scale(
                      scale: badge,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.redAccent,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Asesor que sube con una burbuja de chat "escribiendo...".
  Widget _support(double s, double i, double l) {
    final rise = _iv(i, 0, 0.4, Curves.easeOutBack);
    final bubble = _iv(i, 0.45, 0.7, Curves.easeOutBack);

    return Stack(
      alignment: Alignment.center,
      children: [
        Transform.translate(
          offset: Offset(-7, 8 + s * 0.6 * (1 - rise)),
          child: const Icon(
            Icons.support_agent_rounded,
            size: 46,
            color: Palette.button,
          ),
        ),
        Transform.translate(
          offset: const Offset(20, -24),
          child: Transform.scale(
            scale: bubble,
            alignment: Alignment.bottomLeft,
            child: Container(
              width: 30,
              height: 20,
              decoration: const BoxDecoration(
                color: Palette.button,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(10),
                  topRight: Radius.circular(10),
                  bottomRight: Radius.circular(10),
                  bottomLeft: Radius.circular(3),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int k = 0; k < 3; k++)
                    Transform.translate(
                      offset: Offset(
                        0,
                        -2.5 * _bump(l, k * 0.18, k * 0.18 + 0.36),
                      ),
                      child: Container(
                        width: 4,
                        height: 4,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Silueta que sube, un anillo que se dibuja a su alrededor y un "+" de
  /// registro; en reposo un punto orbita el anillo.
  Widget _profile(double s, double i, double l, bool idle) {
    final rise = _iv(i, 0, 0.45, Curves.easeOutBack);
    final badge = _iv(i, 0.75, 1, Curves.easeOutBack);

    return Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(
          size: Size.square(s),
          painter: _OrbitPainter(
            sweep: _iv(i, 0.35, 0.8, Curves.easeInOutCubic),
            l: l,
            orbit: idle,
            color: Palette.button,
          ),
        ),
        Transform.translate(
          offset: Offset(0, s * 0.6 * (1 - rise)),
          child: Transform.scale(
            scale: 1 + 0.03 * math.sin(2 * math.pi * l),
            child: const Icon(
              Icons.person_outline_rounded,
              size: 46,
              color: Palette.button,
            ),
          ),
        ),
        Transform.translate(
          offset: const Offset(24, 24),
          child: Transform.scale(
            scale: badge,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: Palette.button,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const Icon(
                Icons.add_rounded,
                size: 14,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Carrito que entra rodando, frena inclinándose, recibe una caja y en reposo
/// se mece adelante y atrás (las ruedas giran según lo que avanza).
class _CartPainter extends CustomPainter {
  _CartPainter({required this.i, required this.l, required this.color});

  final double i;
  final double l;
  final Color color;

  static const double _wheelR = 3.8;
  static const double _boxS = 14;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);

    final slide = _iv(i, 0, 0.45, Curves.easeOutCubic);
    final x = -size.width * 0.75 * (1 - slide) + math.sin(2 * math.pi * l) * 3;
    final tilt = -0.14 * _bump(i, 0.4, 0.62);
    final land = 2.2 * _bump(i, 0.84, 1);

    canvas.save();
    canvas.translate(c.dx + x, c.dy + 2 + land);

    _speedLines(canvas, _bump(i, 0.05, 0.5));

    // Inclinación al frenar, con pivote en las ruedas.
    canvas.translate(0, 14);
    canvas.rotate(tilt);
    canvas.translate(0, -14);

    // La caja va antes que el carrito para que quede "dentro" del canasto.
    final boxAppear = _iv(i, 0.5, 0.68, Curves.easeOutBack);
    final boxDrop = _iv(i, 0.7, 0.86, Curves.easeInCubic);
    if (boxAppear > 0) {
      final y = -40 + (-7 - -40) * boxDrop;
      _box(canvas, Offset(2, y), boxAppear);
    }

    final basket = Path()
      ..moveTo(-18.4, -11)
      ..lineTo(21, -11)
      ..lineTo(15, 6)
      ..lineTo(-14, 6)
      ..close();
    canvas.drawPath(basket, Paint()..color = color.withValues(alpha: 0.14));

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(-26, -17)
        ..lineTo(-20, -17)
        ..lineTo(-14, 6)
        ..lineTo(15, 6)
        ..lineTo(21, -11)
        ..lineTo(-18.4, -11),
      stroke,
    );

    final spin = x / _wheelR;
    _wheel(canvas, const Offset(-9, 13), spin);
    _wheel(canvas, const Offset(11, 13), spin);

    canvas.restore();
  }

  void _speedLines(Canvas canvas, double t) {
    if (t <= 0) return;
    final paint = Paint()
      ..color = color.withValues(alpha: 0.55 * t)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final (dy, len) in const [(-8.0, 14.0), (-1.0, 9.0), (6.0, 16.0)]) {
      canvas.drawLine(Offset(-32 - len * t, dy), Offset(-32, dy), paint);
    }
  }

  void _box(Canvas canvas, Offset center, double scale) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: _boxS,
      height: _boxS,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(2.5)),
      Paint()..color = _boxColor,
    );
    canvas.drawRect(
      Rect.fromCenter(center: Offset.zero, width: 3, height: _boxS),
      Paint()..color = _boxTape,
    );
    canvas.restore();
  }

  void _wheel(Canvas canvas, Offset c, double angle) {
    canvas.drawCircle(c, _wheelR, Paint()..color = color);
    canvas.drawCircle(c, 1.5, Paint()..color = Colors.white);
    final spoke = Offset(math.cos(angle), math.sin(angle)) * (_wheelR - 0.8);
    canvas.drawLine(
      c - spoke,
      c + spoke,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.7)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _CartPainter old) =>
      old.i != i || old.l != l || old.color != color;
}

/// Bolsa que cae, se aplasta al tocar el suelo, el asa se balancea y aparece
/// un check; en reposo el asa se mece y brillan unos destellos.
class _BagPainter extends CustomPainter {
  _BagPainter({
    required this.i,
    required this.l,
    required this.color,
    required this.check,
  });

  final double i;
  final double l;
  final Color color;
  final Color check;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);

    _sparkles(canvas, c, _iv(i, 0.8, 1));

    final fall = _iv(i, 0, 0.42, Curves.easeInCubic);
    final squash = _bump(i, 0.42, 0.62);
    final rebound = -5 * _bump(i, 0.6, 0.78);
    final swingT = _iv(i, 0.45, 1);
    final swing = math.sin(swingT * math.pi * 4) * 0.45 * (1 - swingT) +
        math.sin(2 * math.pi * l) * 0.10;

    canvas.save();
    canvas.translate(c.dx, c.dy + 2 - size.height * 0.85 * (1 - fall) + rebound);

    // Aplastado con pivote en la base de la bolsa.
    canvas.translate(0, 18);
    canvas.scale(1 + 0.14 * squash, 1 - 0.16 * squash);
    canvas.translate(0, -18);

    final body = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-16, -8, 16, 18),
      const Radius.circular(5),
    );
    canvas.drawRRect(body, Paint()..color = color.withValues(alpha: 0.14));

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(body, stroke);

    final k = swing * 14;
    canvas.drawPath(
      Path()
        ..moveTo(-8, -8)
        ..cubicTo(-8 + k, -24, 8 + k, -24, 8, -8),
      stroke,
    );

    final badge = _iv(i, 0.72, 0.95, Curves.easeOutBack);
    if (badge > 0) {
      canvas.save();
      canvas.translate(15, -8);
      canvas.scale(badge * (1 + 0.06 * math.sin(2 * math.pi * l)));
      canvas.drawCircle(Offset.zero, 9.5, Paint()..color = Colors.white);
      canvas.drawCircle(Offset.zero, 8, Paint()..color = check);
      canvas.drawPath(
        Path()
          ..moveTo(-3.6, 0.2)
          ..lineTo(-1, 2.8)
          ..lineTo(3.8, -2.4),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();
    }

    canvas.restore();
  }

  void _sparkles(Canvas canvas, Offset c, double appear) {
    if (appear <= 0) return;
    const spots = [(-30.0, -20.0, 0.0), (28.0, -28.0, 0.33), (-27.0, 18.0, 0.66)];
    for (final (dx, dy, phase) in spots) {
      final tw = 0.5 + 0.5 * math.sin(2 * math.pi * (l + phase));
      final r = 3.5 + 1.5 * tw;
      final p = c + Offset(dx, dy);
      final paint = Paint()
        ..color = color.withValues(alpha: appear * (0.25 + 0.5 * tw))
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p - Offset(r, 0), p + Offset(r, 0), paint);
      canvas.drawLine(p - Offset(0, r), p + Offset(0, r), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BagPainter old) =>
      old.i != i || old.l != l || old.color != color;
}

/// Estallido (anillo + puntitos) al aparecer el corazón y corazoncitos que
/// suben en reposo.
class _HeartFxPainter extends CustomPainter {
  _HeartFxPainter({required this.i, required this.l, required this.float});

  final double i;
  final double l;
  final bool float;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);

    final ring = _iv(i, 0.3, 0.75, Curves.easeOutCubic);
    if (ring > 0 && ring < 1) {
      canvas.drawCircle(
        c,
        18 + 28 * ring,
        Paint()
          ..color = Palette.button.withValues(alpha: 0.5 * (1 - ring))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6 * (1 - ring),
      );
    }

    final dots = _iv(i, 0.35, 0.9, Curves.easeOutCubic);
    if (dots > 0 && dots < 1) {
      for (int k = 0; k < 8; k++) {
        final a = k * math.pi / 4 + math.pi / 8;
        final p = c + Offset(math.cos(a), math.sin(a)) * (22 + 22 * dots);
        canvas.drawCircle(
          p,
          3 * (1 - dots),
          Paint()..color = k.isEven ? Palette.button : _pink,
        );
      }
    }

    if (!float) return;
    for (int k = 0; k < 2; k++) {
      final t = (l + k * 0.5) % 1;
      final p = c +
          Offset(
            (k == 0 ? -24 : 24) + math.sin(t * 2 * math.pi) * 4,
            30 - 62 * t,
          );
      canvas.drawPath(
        _heartPath(p, 9),
        Paint()
          ..color = (k == 0 ? _pink : Palette.button).withValues(
            alpha: 0.55 * math.sin(math.pi * t),
          ),
      );
    }
  }

  static Path _heartPath(Offset c, double w) {
    final h = w * 0.9;
    return Path()
      ..moveTo(c.dx, c.dy + h * 0.35)
      ..cubicTo(
        c.dx - w * 0.6,
        c.dy - h * 0.1,
        c.dx - w * 0.25,
        c.dy - h * 0.6,
        c.dx,
        c.dy - h * 0.2,
      )
      ..cubicTo(
        c.dx + w * 0.25,
        c.dy - h * 0.6,
        c.dx + w * 0.6,
        c.dy - h * 0.1,
        c.dx,
        c.dy + h * 0.35,
      )
      ..close();
  }

  @override
  bool shouldRepaint(covariant _HeartFxPainter old) =>
      old.i != i || old.l != l || old.float != float;
}

/// Ondas de sonido a los lados de la campana; [amp] sigue la fuerza del
/// vaivén.
class _WavesPainter extends CustomPainter {
  _WavesPainter({required this.amp, required this.color});

  final double amp;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (amp <= 0.02) return;
    final c = size.center(Offset.zero) + const Offset(0, -2);
    for (final (r, a) in const [(28.0, 0.7), (35.0, 0.4)]) {
      final paint = Paint()
        ..color = color.withValues(alpha: a * amp)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      final rect = Rect.fromCircle(center: c, radius: r);
      canvas.drawArc(rect, -0.45, 0.9, false, paint);
      canvas.drawArc(rect, math.pi - 0.45, 0.9, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WavesPainter old) =>
      old.amp != amp || old.color != color;
}

/// Anillo que se dibuja alrededor del perfil; en reposo un punto lo recorre.
class _OrbitPainter extends CustomPainter {
  _OrbitPainter({
    required this.sweep,
    required this.l,
    required this.orbit,
    required this.color,
  });

  final double sweep;
  final double l;
  final bool orbit;
  final Color color;

  static const double _r = 34;

  @override
  void paint(Canvas canvas, Size size) {
    if (sweep <= 0) return;
    final c = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: c, radius: _r);

    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * sweep,
      false,
      Paint()
        ..color = color.withValues(alpha: 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    if (!orbit) return;
    final a = -math.pi / 2 + 2 * math.pi * l;
    canvas.drawArc(
      rect,
      a - 0.7,
      0.7,
      false,
      Paint()
        ..color = color.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      c + Offset(math.cos(a), math.sin(a)) * _r,
      3.6,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter old) =>
      old.sweep != sweep || old.l != l || old.orbit != orbit;
}
