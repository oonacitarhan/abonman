import 'dart:math' as math;

import 'core.dart';

/// Illustrated empty states. Hand-built geometric vectors in the Night
/// Floodlight palette: chalk pitch lines, surface fills, at most one accent
/// element per scene, no emoji.
enum EmptyArt { fixture, squad, stats, search, votes, groups, generic }

class EmptyIllustration extends StatelessWidget {
  const EmptyIllustration(this.art, {super.key, this.size = 132});
  final EmptyArt art;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ExcludeSemantics(
      child: SizedBox(
        width: size * 1.3,
        height: size,
        child: CustomPaint(painter: _ArtPainter(art, c)),
      ),
    );
  }
}

/// Every scene is drawn on a fixed 172 x 132 canvas and scaled to fit.
const _artW = 172.0;
const _artH = 132.0;

class _ArtPainter extends CustomPainter {
  const _ArtPainter(this.art, this.c);
  final EmptyArt art;
  final Palette c;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / _artW, size.height / _artH);
    canvas.save();
    canvas.translate(
      (size.width - _artW * s) / 2,
      (size.height - _artH * s) / 2,
    );
    canvas.scale(s);
    switch (art) {
      case EmptyArt.fixture:
        _fixture(canvas);
      case EmptyArt.squad:
        _squad(canvas);
      case EmptyArt.stats:
        _stats(canvas);
      case EmptyArt.search:
        _search(canvas);
      case EmptyArt.votes:
        _votes(canvas);
      case EmptyArt.groups:
        _groups(canvas);
      case EmptyArt.generic:
        _generic(canvas);
    }
    canvas.restore();
  }

  // ---- paint helpers -----------------------------------------------------

  Paint _stroke(Color color, [double width = 1.6]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = color;

  Paint _fill(Color color) => Paint()
    ..style = PaintingStyle.fill
    ..color = color;

  /// Chalk line that stays readable on both grounds.
  Color get _chalk => c.secondary.withValues(alpha: c.dark ? .62 : .7);
  Color get _faint => c.secondary.withValues(alpha: c.dark ? .3 : .34);

  void _ground(Canvas canvas, double y, {double inset = 14}) {
    canvas.drawLine(
      Offset(inset, y),
      Offset(_artW - inset, y),
      _stroke(_faint, 1.4),
    );
  }

  void _dot(Canvas canvas, Offset center, double r, Color color) =>
      canvas.drawCircle(center, r, _fill(color));

  /// Short-sleeve shirt outline, [top] is the middle of the collar.
  Path _shirt(Offset top, double w, double h) {
    Offset p(double x, double y) => top + Offset(x * w, y * h);
    return Path()
      ..moveTo(p(-.17, 0).dx, p(-.17, 0).dy)
      ..quadraticBezierTo(
        p(0, .16).dx,
        p(0, .16).dy,
        p(.17, 0).dx,
        p(.17, 0).dy,
      )
      ..lineTo(p(.36, .05).dx, p(.36, .05).dy)
      ..lineTo(p(.62, .24).dx, p(.62, .24).dy)
      ..lineTo(p(.47, .38).dx, p(.47, .38).dy)
      ..lineTo(p(.37, .29).dx, p(.37, .29).dy)
      ..lineTo(p(.37, 1).dx, p(.37, 1).dy)
      ..lineTo(p(-.37, 1).dx, p(-.37, 1).dy)
      ..lineTo(p(-.37, .29).dx, p(-.37, .29).dy)
      ..lineTo(p(-.47, .38).dx, p(-.47, .38).dy)
      ..lineTo(p(-.62, .24).dx, p(-.62, .24).dy)
      ..lineTo(p(-.36, .05).dx, p(-.36, .05).dy)
      ..close();
  }

  void _ball(Canvas canvas, Offset o, double r) {
    canvas.drawCircle(o, r, _fill(c.surface));
    canvas.drawCircle(o, r, _stroke(c.secondary, 1.8));
    final patch = Path();
    for (var i = 0; i < 5; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / 5;
      final pt = o + Offset(math.cos(a), math.sin(a)) * (r * .36);
      if (i == 0) {
        patch.moveTo(pt.dx, pt.dy);
      } else {
        patch.lineTo(pt.dx, pt.dy);
      }
      final seamFrom = o + Offset(math.cos(a), math.sin(a)) * (r * .36);
      final seamTo = o + Offset(math.cos(a), math.sin(a)) * (r * .98);
      canvas.drawLine(seamFrom, seamTo, _stroke(c.secondary, 1.3));
    }
    patch.close();
    canvas.drawPath(patch, _fill(c.secondary));
  }

  // ---- fixture: calendar page over a pitch in perspective ----------------

  void _fixture(Canvas canvas) {
    // Pitch in perspective.
    final chalk = _stroke(_chalk, 1.5);
    final pitch = Path()
      ..moveTo(46, 84)
      ..lineTo(126, 84)
      ..lineTo(162, 124)
      ..lineTo(10, 124)
      ..close();
    canvas.drawPath(pitch, _fill(c.field));
    canvas.drawPath(pitch, chalk);
    // Halfway line and centre circle.
    canvas.drawLine(const Offset(28, 104), const Offset(144, 104), chalk);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(86, 104), width: 44, height: 12),
      chalk,
    );
    _dot(canvas, const Offset(86, 104), 1.8, _chalk);
    // Far penalty area.
    canvas.drawPath(
      Path()
        ..moveTo(66, 84)
        ..lineTo(70, 92)
        ..lineTo(102, 92)
        ..lineTo(106, 84),
      chalk,
    );

    // Corner flag on the right touchline.
    canvas.drawLine(const Offset(127, 84), const Offset(127, 66), chalk);
    canvas.drawPath(
      Path()
        ..moveTo(127, 66)
        ..lineTo(139, 70)
        ..lineTo(127, 74)
        ..close(),
      _fill(c.pressed),
    );
    canvas.drawPath(
      Path()
        ..moveTo(127, 66)
        ..lineTo(139, 70)
        ..lineTo(127, 74)
        ..close(),
      chalk,
    );

    // Tear-off calendar page with a ragged bottom edge.
    const l = 40.0, r = 112.0, t = 10.0, b = 74.0;
    final page = Path()..moveTo(l, t);
    page.lineTo(r, t);
    page.lineTo(r, b);
    const teeth = 9;
    for (var i = 1; i <= teeth; i++) {
      final x = r - (r - l) * i / teeth;
      page.lineTo(x, b + (i.isOdd ? 4 : 0));
    }
    page.close();
    canvas.drawPath(page.shift(const Offset(2, 3)), _fill(c.pressed));
    canvas.drawPath(page, _fill(c.surface));
    canvas.drawPath(page, _stroke(c.secondary, 1.8));
    // Header band and binder rings.
    canvas.drawRect(const Rect.fromLTRB(l, t, r, t + 15), _fill(c.pressed));
    canvas.drawLine(
      const Offset(l, t + 15),
      const Offset(r, t + 15),
      _stroke(c.secondary, 1.4),
    );
    canvas.drawRect(
      const Rect.fromLTRB(l, t, r, t + 15),
      _stroke(c.secondary, 1.8),
    );
    for (final x in [58.0, 94.0]) {
      canvas.drawLine(Offset(x, t - 4), Offset(x, t + 5), _stroke(c.ink, 2.6));
    }
    // Empty date grid, one day waiting for a match.
    const cols = 4, rows = 3;
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final rect = Rect.fromLTWH(
          l + 9 + col * 15.5,
          t + 24 + row * 14,
          10,
          8,
        );
        final rr = RRect.fromRectAndRadius(rect, const Radius.circular(2));
        if (row == 1 && col == 2) {
          canvas.drawRRect(rr, _fill(c.accent));
        } else {
          canvas.drawRRect(rr, _stroke(c.strong, 1.3));
        }
      }
    }
  }

  // ---- squad: empty hangers on a bench rail ------------------------------

  void _squad(Canvas canvas) {
    final rail = _stroke(c.secondary, 2.4);
    // Wall rail with brackets.
    canvas.drawLine(const Offset(10, 20), const Offset(162, 20), rail);
    for (final x in [18.0, 154.0]) {
      canvas.drawLine(Offset(x, 20), Offset(x, 28), _stroke(c.secondary, 2));
    }
    const xs = [30.0, 70.0, 110.0, 146.0];
    for (var i = 0; i < xs.length; i++) {
      final x = xs[i];
      // Hook.
      canvas.drawPath(
        Path()
          ..moveTo(x, 20)
          ..lineTo(x, 25)
          ..arcToPoint(
            Offset(x + 4.5, 29),
            radius: const Radius.circular(4.5),
            clockwise: false,
          ),
        _stroke(c.secondary, 1.6),
      );
      // Hanger.
      final hanger = Path()
        ..moveTo(x - 17, 40)
        ..lineTo(x, 30)
        ..lineTo(x + 17, 40);
      canvas.drawPath(hanger, _stroke(c.secondary, 1.6));
      if (i == 3) {
        // Empty slot: bare hanger with a dashed shirt outline.
        final ghost = _shirt(Offset(x, 36), 36, 44);
        final metrics = ghost.computeMetrics();
        for (final m in metrics) {
          for (double d = 0; d < m.length; d += 7) {
            canvas.drawPath(
              m.extractPath(d, math.min(d + 3.5, m.length)),
              _stroke(c.strong, 1.5),
            );
          }
        }
        continue;
      }
      final shirt = _shirt(Offset(x, 36), 36, 44);
      final lime = i == 2;
      canvas.drawPath(shirt, _fill(lime ? c.accent : c.field));
      canvas.drawPath(shirt, _stroke(lime ? c.accent : c.secondary, 1.8));
      if (!lime) {
        // Collar trim and a blank number panel.
        canvas.drawLine(
          Offset(x - 5, 37),
          Offset(x + 5, 37),
          _stroke(c.strong, 1.4),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x, 56), width: 12, height: 14),
            const Radius.circular(2),
          ),
          _stroke(c.strong, 1.3),
        );
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x, 56), width: 12, height: 14),
            const Radius.circular(2),
          ),
          _stroke(c.onAccent.withValues(alpha: .55), 1.4),
        );
      }
    }
    // Bench.
    final seat = RRect.fromRectAndRadius(
      const Rect.fromLTRB(14, 100, 158, 109),
      const Radius.circular(3),
    );
    canvas.drawRRect(seat, _fill(c.pressed));
    canvas.drawRRect(seat, _stroke(c.secondary, 1.8));
    for (final x in [30.0, 142.0]) {
      canvas.drawLine(Offset(x, 109), Offset(x, 124), _stroke(c.secondary, 2));
    }
    canvas.drawLine(
      const Offset(22, 124),
      const Offset(38, 124),
      _stroke(c.secondary, 2),
    );
    canvas.drawLine(
      const Offset(134, 124),
      const Offset(150, 124),
      _stroke(c.secondary, 2),
    );
    // Boots waiting under the bench.
    for (final x in [70.0, 84.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, 124)
          ..lineTo(x, 116)
          ..lineTo(x + 5, 116)
          ..lineTo(x + 6, 120)
          ..lineTo(x + 10, 122)
          ..lineTo(x + 10, 124)
          ..close(),
        _stroke(_chalk, 1.4),
      );
    }
  }

  // ---- stats: goal frame holding bar columns ------------------------------

  void _stats(Canvas canvas) {
    const left = 22.0, right = 150.0, top = 18.0, base = 112.0;
    final frame = Rect.fromLTRB(left, top, right, base);
    // Net.
    canvas.save();
    canvas.clipRect(frame);
    final net = _stroke(c.strong, 1);
    for (double x = left - 100; x < right + 100; x += 10) {
      canvas.drawLine(Offset(x, top), Offset(x + 100, base), net);
      canvas.drawLine(Offset(x + 100, top), Offset(x, base), net);
    }
    canvas.restore();
    // Bars: one shot at each match, newest in lime.
    const heights = [20.0, 34.0, 28.0, 50.0, 70.0];
    for (var i = 0; i < heights.length; i++) {
      final x = 36 + i * 22.0;
      final h = heights[i];
      final rr = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, base - h, 14, h),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      canvas.drawRRect(rr, _fill(i == 4 ? c.accent : c.pressed));
      canvas.drawRRect(rr, _stroke(i == 4 ? c.accent : c.secondary, 1.6));
    }
    // Posts and crossbar.
    final post = _stroke(c.ink.withValues(alpha: c.dark ? .85 : .8), 3.2);
    canvas.drawPath(
      Path()
        ..moveTo(left, base)
        ..lineTo(left, top)
        ..lineTo(right, top)
        ..lineTo(right, base),
      post,
    );
    _ground(canvas, base + 1.6, inset: 6);
  }

  // ---- search: magnifier over the centre circle ---------------------------

  void _search(Canvas canvas) {
    // Pitch fragment: halfway line and centre circle.
    final chalk = _stroke(_chalk, 1.6);
    final pitch = RRect.fromRectAndRadius(
      const Rect.fromLTRB(14, 12, 158, 122),
      const Radius.circular(8),
    );
    canvas.drawRRect(pitch, _fill(c.field));
    canvas.drawRRect(pitch, chalk);
    canvas.drawLine(const Offset(86, 12), const Offset(86, 122), chalk);
    canvas.drawCircle(const Offset(86, 67), 30, chalk);
    _dot(canvas, const Offset(86, 67), 2.2, _chalk);
    // Penalty-area edges peeking in.
    canvas.drawPath(
      Path()
        ..moveTo(14, 38)
        ..lineTo(32, 38)
        ..lineTo(32, 96)
        ..lineTo(14, 96),
      chalk,
    );
    canvas.drawPath(
      Path()
        ..moveTo(158, 38)
        ..lineTo(140, 38)
        ..lineTo(140, 96)
        ..lineTo(158, 96),
      chalk,
    );

    // Magnifier.
    const lens = Offset(100, 60);
    const radius = 25.0;
    final handle = Path()
      ..moveTo(lens.dx + radius * .72, lens.dy + radius * .72)
      ..lineTo(142, 102);
    canvas.drawPath(handle, _stroke(c.ground, 13));
    canvas.drawPath(handle, _stroke(c.secondary, 10));
    canvas.drawPath(handle, _stroke(c.pressed, 6.6));
    canvas.drawCircle(lens, radius + 3, _fill(c.ground));
    canvas.drawCircle(lens, radius, _fill(c.surface));
    // Magnified marks inside the lens.
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: lens, radius: radius - 1)),
    );
    canvas.drawCircle(const Offset(86, 67), 44, _stroke(_chalk, 2.4));
    _dot(canvas, const Offset(86, 67), 4.2, c.accent);
    canvas.drawLine(
      const Offset(86, 0),
      const Offset(86, 132),
      _stroke(_chalk, 2.4),
    );
    canvas.restore();
    canvas.drawCircle(lens, radius, _stroke(c.secondary, 3.2));
    // Glint.
    canvas.drawPath(
      Path()
        ..addArc(Rect.fromCircle(center: lens, radius: radius - 6), 3.5, .9),
      _stroke(c.ink.withValues(alpha: .35), 1.6),
    );
  }

  // ---- votes: scoreboard with ten empty cells -----------------------------

  void _votes(Canvas canvas) {
    final board = RRect.fromRectAndRadius(
      const Rect.fromLTRB(12, 14, 160, 98),
      const Radius.circular(8),
    );
    canvas.drawRRect(board, _fill(c.surface));
    canvas.drawRRect(board, _stroke(c.secondary, 2));
    // Header band: an unplayed "- : -" score.
    canvas.save();
    canvas.clipRRect(board);
    canvas.drawRect(const Rect.fromLTRB(12, 14, 160, 32), _fill(c.pressed));
    canvas.restore();
    canvas.drawRRect(board, _stroke(c.secondary, 2));
    canvas.drawLine(
      const Offset(12, 32),
      const Offset(160, 32),
      _stroke(c.secondary, 1.4),
    );
    final dash = _stroke(c.secondary, 2.2);
    canvas.drawLine(const Offset(70, 23), const Offset(79, 23), dash);
    canvas.drawLine(const Offset(93, 23), const Offset(102, 23), dash);
    _dot(canvas, const Offset(86, 20.5), 1.4, c.secondary);
    _dot(canvas, const Offset(86, 25.5), 1.4, c.secondary);
    // Ten cells, 1 to 10. One lit.
    for (var i = 0; i < 10; i++) {
      final row = i ~/ 5, col = i % 5;
      final rect = Rect.fromLTWH(24 + col * 25.0, 41 + row * 25.0, 20, 20);
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(4));
      if (i == 6) {
        canvas.drawRRect(rr, _fill(c.accent));
        // Unwritten number mark.
        canvas.drawLine(
          rect.center + const Offset(-4, 0),
          rect.center + const Offset(4, 0),
          _stroke(c.onAccent, 2),
        );
      } else {
        canvas.drawRRect(rr, _fill(c.field));
        canvas.drawRRect(rr, _stroke(c.strong, 1.4));
        canvas.drawLine(
          rect.center + const Offset(-3, 0),
          rect.center + const Offset(3, 0),
          _stroke(c.strong, 1.6),
        );
      }
    }
    // Posts.
    for (final x in [44.0, 128.0]) {
      canvas.drawLine(Offset(x, 98), Offset(x, 122), _stroke(c.secondary, 2.4));
      canvas.drawLine(
        Offset(x - 9, 122),
        Offset(x + 9, 122),
        _stroke(c.secondary, 2.4),
      );
    }
    canvas.drawLine(
      const Offset(44, 108),
      const Offset(128, 108),
      _stroke(_faint, 1.4),
    );
  }

  // ---- groups: two bibs and a shared centre circle ------------------------

  void _groups(Canvas canvas) {
    final chalk = _stroke(_chalk, 1.5);
    // Centre circle and halfway line behind.
    canvas.drawCircle(const Offset(86, 66), 52, chalk);
    canvas.drawLine(const Offset(86, 8), const Offset(86, 124), chalk);
    _ground(canvas, 124, inset: 8);

    // Back bib, tilted left.
    canvas.save();
    canvas.translate(64, 30);
    canvas.rotate(-.1);
    final back = _shirt(Offset.zero, 62, 74);
    canvas.drawPath(back, _fill(c.pressed));
    canvas.drawPath(back, _stroke(c.secondary, 1.8));
    canvas.restore();

    // Front bib, tilted right, with the single lime mark.
    canvas.save();
    canvas.translate(108, 38);
    canvas.rotate(.08);
    final front = _shirt(Offset.zero, 62, 74);
    canvas.drawPath(front, _fill(c.surface));
    canvas.drawPath(front, _stroke(c.secondary, 1.8));
    final stripe = Path()
      ..moveTo(-10.5, 0)
      ..quadraticBezierTo(0, 12, 10.5, 0);
    canvas.drawPath(stripe, _stroke(c.accent, 3.4));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: const Offset(0, 38), width: 22, height: 26),
        const Radius.circular(3),
      ),
      _stroke(c.strong, 1.5),
    );
    canvas.restore();
    canvas.drawLine(
      const Offset(53, 58),
      const Offset(61, 58),
      _stroke(c.strong, 1.5),
    );
  }

  // ---- generic: ball on the penalty spot ----------------------------------

  void _generic(Canvas canvas) {
    final chalk = _stroke(_chalk, 1.6);
    // Penalty area in perspective: goal line, area, six-yard box, arc.
    canvas.drawLine(const Offset(8, 30), const Offset(164, 30), chalk);
    final area = Path()
      ..moveTo(34, 30)
      ..lineTo(20, 112)
      ..lineTo(152, 112)
      ..lineTo(138, 30);
    canvas.drawPath(area, chalk);
    canvas.drawPath(
      Path()
        ..moveTo(62, 30)
        ..lineTo(57, 52)
        ..lineTo(115, 52)
        ..lineTo(110, 30),
      chalk,
    );
    canvas.drawArc(
      Rect.fromCenter(center: const Offset(86, 112), width: 72, height: 26),
      0,
      math.pi,
      false,
      chalk,
    );
    // Shadow, spot, ball.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(88, 88), width: 34, height: 8),
      _fill(c.strong),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(86, 87), width: 12, height: 5),
      _fill(c.accent),
    );
    _ball(canvas, const Offset(86, 68), 17);
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.art != art || old.c.dark != c.dark;
}
