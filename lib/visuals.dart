import 'dart:math' as math;

import 'core.dart';

/// Geometric visual primitives shared by the match, roster and stats screens.
/// Everything is drawn with vectors so it stays crisp on every density and
/// never relies on color alone: shapes, numerals and labels carry the meaning.

Path _jerseyPath(Size s) {
  final w = s.width, h = s.height;
  Offset p(double x, double y) => Offset(w * x, h * y);
  return Path()
    ..moveTo(p(.30, .10).dx, p(.30, .10).dy)
    ..lineTo(p(.40, .06).dx, p(.40, .06).dy)
    ..quadraticBezierTo(
      p(.50, .24).dx,
      p(.50, .24).dy,
      p(.60, .06).dx,
      p(.60, .06).dy,
    )
    ..lineTo(p(.70, .10).dx, p(.70, .10).dy)
    ..lineTo(p(.99, .27).dx, p(.99, .27).dy)
    ..lineTo(p(.86, .47).dx, p(.86, .47).dy)
    ..lineTo(p(.76, .40).dx, p(.76, .40).dy)
    ..lineTo(p(.76, .94).dx, p(.76, .94).dy)
    ..lineTo(p(.24, .94).dx, p(.24, .94).dy)
    ..lineTo(p(.24, .40).dx, p(.24, .40).dy)
    ..lineTo(p(.14, .47).dx, p(.14, .47).dy)
    ..lineTo(p(.01, .27).dx, p(.01, .27).dy)
    ..close();
}

class _JerseyPainter extends CustomPainter {
  const _JerseyPainter(this.fill, this.edge, this.trim);
  final Color fill, edge, trim;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _jerseyPath(size);
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = edge,
    );
    // Collar trim keeps white and black kits readable on dark and light grounds.
    final collar = Path()
      ..moveTo(size.width * .40, size.height * .06)
      ..quadraticBezierTo(
        size.width * .50,
        size.height * .24,
        size.width * .60,
        size.height * .06,
      );
    canvas.drawPath(
      collar,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * .07
        ..strokeCap = StrokeCap.round
        ..color = trim,
    );
  }

  @override
  bool shouldRepaint(_JerseyPainter old) =>
      old.fill != fill || old.edge != edge || old.trim != trim;
}

/// A team kit drawn as a jersey in the team's real shirt color.
class KitBadge extends StatelessWidget {
  const KitBadge(this.hex, {super.key, this.size = 28, this.label});
  final String? hex;
  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = parseKitColor(hex, fallback: c.pressed);
    final ring = needsKitRing(color, c.dark);
    final edge = ring ? c.secondary : color.withValues(alpha: 0);
    final trim = kitInk(color).withValues(alpha: .55);
    final badge = SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _JerseyPainter(color, edge, trim)),
    );
    return label == null
        ? ExcludeSemantics(child: badge)
        : Semantics(label: label, image: true, child: badge);
  }
}

String _tr(DateTime when, String pattern) =>
    DateFormat(pattern, 'tr_TR').format(turkeyTime(when));

/// Day-of-month block with month and weekday, replacing "15 Aralık Çarşamba".
class DateBlock extends StatelessWidget {
  const DateBlock(this.when, {super.key, this.compact = false});
  final DateTime when;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final width = compact ? 46.0 : 56.0;
    return Semantics(
      label: _tr(when, 'd MMMM EEEE'),
      excludeSemantics: true,
      child: Container(
        width: width,
        padding: EdgeInsets.symmetric(vertical: compact ? 6 : 8),
        decoration: BoxDecoration(
          color: c.field,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _tr(when, 'MMM').toUpperCase(),
              style: TextStyle(
                color: c.accent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: .6,
                height: 1.2,
              ),
            ),
            Text(_tr(when, 'dd'), style: board(compact ? 24 : 32)),
            Text(
              _tr(when, 'EEE').toUpperCase(),
              style: TextStyle(
                color: c.secondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: .4,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Icon and value pair for facts such as time, format and venue.
class Fact extends StatelessWidget {
  const Fact(this.icon, this.text, {super.key, this.color, this.maxLines = 1});
  final IconData icon;
  final String text;
  final Color? color;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color ?? c.secondary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: color ?? c.ink,
            ),
          ),
        ),
      ],
    );
  }
}

/// Two kits facing each other with an optional score between them.
class KitVersus extends StatelessWidget {
  const KitVersus({
    super.key,
    required this.nameA,
    required this.nameB,
    required this.colorA,
    required this.colorB,
    this.scoreA,
    this.scoreB,
    this.large = false,
    this.compact = false,
  });
  final String nameA, nameB;
  final String? colorA, colorB;
  final int? scoreA, scoreB;
  final bool large, compact;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scored = scoreA != null && scoreB != null;
    final aWon = scored && scoreA! > scoreB!;
    final bWon = scored && scoreB! > scoreA!;
    final badge = large ? 36.0 : (compact ? 24.0 : 28.0);
    TextStyle nameStyle(bool dim) => TextStyle(
      fontSize: large ? 16 : (compact ? 13 : 14),
      fontWeight: FontWeight.w600,
      color: dim ? c.secondary : c.ink,
    );
    final middle = scored
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$scoreA',
                  style: board(
                    large ? 38 : (compact ? 24 : 28),
                    color: bWon ? c.secondary : c.ink,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '-',
                    style: board(
                      large ? 28 : (compact ? 16 : 20),
                      color: c.muted,
                    ),
                  ),
                ),
                Text(
                  '$scoreB',
                  style: board(
                    large ? 38 : (compact ? 24 : 28),
                    color: aWon ? c.secondary : c.ink,
                  ),
                ),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text('VS', style: board(large ? 20 : 16, color: c.muted)),
          );
    return Semantics(
      label: scored
          ? '$nameA $scoreA, $nameB $scoreB'
          : '$nameA ile $nameB karşılaşıyor',
      excludeSemantics: true,
      child: Row(
        children: [
          KitBadge(colorA, size: badge),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              nameA,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: nameStyle(bWon),
            ),
          ),
          Flexible(
            child: FittedBox(fit: BoxFit.scaleDown, child: middle),
          ),
          Expanded(
            child: Text(
              nameB,
              maxLines: 1,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: nameStyle(aWon),
            ),
          ),
          const SizedBox(width: 8),
          KitBadge(colorB, size: badge),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.track, this.fill, this.stroke);
  final double value;
  final Color track, fill;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(arc, 0, math.pi * 2, false, base);
    if (value <= 0) return;
    canvas.drawArc(
      arc,
      -math.pi / 2,
      math.pi * 2 * value.clamp(0, 1),
      false,
      base
        ..color = fill
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.track != track || old.fill != fill;
}

/// A circular progress meter with a tabular value in the middle.
class FillRing extends StatelessWidget {
  const FillRing({
    super.key,
    required this.value,
    this.size = 56,
    this.stroke = 5,
    this.color,
    this.center,
    this.semanticLabel,
  });
  final double value;
  final double size, stroke;
  final Color? color;
  final Widget? center;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0, 1).toDouble()),
          duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
          curve: const Cubic(0.23, 1, 0.32, 1),
          builder: (context, v, child) => CustomPaint(
            painter: _RingPainter(v, c.pressed, color ?? c.accent, stroke),
            child: Center(child: child),
          ),
          child: center,
        ),
      ),
    );
  }
}

/// Wins, draws and losses as one proportional bar.
class RecordBar extends StatelessWidget {
  const RecordBar({
    super.key,
    required this.wins,
    required this.draws,
    required this.losses,
    this.height = 6,
  });
  final int wins, draws, losses;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final total = wins + draws + losses;
    Widget seg(int n, Color color) => Expanded(
      flex: n,
      child: Container(
        height: height,
        margin: const EdgeInsets.only(right: 2),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(height),
        ),
      ),
    );
    return Semantics(
      label: '$wins galibiyet, $draws beraberlik, $losses mağlubiyet',
      excludeSemantics: true,
      child: total == 0
          ? Container(
              height: height,
              decoration: BoxDecoration(
                color: c.pressed,
                borderRadius: BorderRadius.circular(height),
              ),
            )
          : ClipRect(
              child: Row(
                children: [
                  if (wins > 0) seg(wins, c.success),
                  if (draws > 0) seg(draws, c.warning),
                  if (losses > 0) seg(losses, c.danger),
                ],
              ),
            ),
    );
  }
}

/// A single horizontal meter, filled in proportion to [value] of [max].
class ValueMeter extends StatelessWidget {
  const ValueMeter(
    this.value, {
    super.key,
    this.max = 1,
    this.color,
    this.height = 5,
  });
  final double value, max;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fraction = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: Container(
        height: height,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: c.pressed,
          borderRadius: BorderRadius.circular(height),
        ),
        child: FractionallySizedBox(
          widthFactor: fraction,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color ?? c.accent,
              borderRadius: BorderRadius.circular(height),
            ),
            child: SizedBox(height: height),
          ),
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter(this.values, this.line, this.guide, this.min, this.max);
  final List<double> values;
  final Color line, guide;
  final double min, max;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final pad = 3.0;
    final span = (max - min).abs() < .001 ? 1.0 : max - min;
    Offset at(int i) {
      final x = values.length == 1
          ? size.width / 2
          : pad + (size.width - pad * 2) * i / (values.length - 1);
      final y = pad + (size.height - pad * 2) * (1 - (values[i] - min) / span);
      return Offset(x, y);
    }

    canvas.drawLine(
      Offset(0, size.height - .5),
      Offset(size.width, size.height - .5),
      Paint()
        ..color = guide
        ..strokeWidth = 1,
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = line,
    );
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(
        at(i),
        i == values.length - 1 ? 3.4 : 2,
        Paint()..color = line,
      );
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.values != values || old.line != line || old.guide != guide;
}

/// Rating trend over the last few matches on a fixed 1–10 scale.
class RatingSparkline extends StatelessWidget {
  const RatingSparkline(
    this.values, {
    super.key,
    this.width = 84,
    this.height = 30,
    this.color,
  });
  final List<num> values;
  final double width, height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final data = [for (final v in values) v.toDouble()];
    // Fit the range around the data (at least two points tall) so a trend
    // between 7 and 8 stays visible instead of flattening on a 1-10 axis.
    final lo = data.isEmpty ? 1.0 : data.reduce(math.min);
    final hi = data.isEmpty ? 10.0 : data.reduce(math.max);
    final span = math.max(hi - lo, 2.0);
    final mid = (hi + lo) / 2;
    final min = (mid - span / 2).clamp(1.0, 10.0 - span);
    final max = min + span;
    return Semantics(
      label:
          'Son maç puanları: ${data.map((v) => v.toStringAsFixed(1).replaceAll('.', ',')).join(', ')}',
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _SparkPainter(data, color ?? c.accent, c.line, min, max),
        ),
      ),
    );
  }
}

/// Where a position plays, drawn as a dot on a mini pitch.
class _PitchGlyphPainter extends CustomPainter {
  const _PitchGlyphPainter(this.code, this.line, this.dot);
  final String code;
  final Color line, dot;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = line;
    canvas.drawRRect(r.deflate(.5), stroke);
    canvas.drawLine(
      Offset(1, size.height / 2),
      Offset(size.width - 1, size.height / 2),
      stroke,
    );
    final y = switch (code) {
      'KL' => .86,
      'DEF' => .66,
      'ORT' => .42,
      _ => .16,
    };
    canvas.drawCircle(
      Offset(size.width / 2, size.height * y),
      code == 'KL' ? 3 : 2.8,
      Paint()..color = dot,
    );
  }

  @override
  bool shouldRepaint(_PitchGlyphPainter old) =>
      old.code != code || old.line != line || old.dot != dot;
}

/// Compact position tag: mini pitch plus the code.
class PositionTag extends StatelessWidget {
  const PositionTag(this.code, {super.key, this.primary = true});
  final String code;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final keeper = code == 'KL';
    final tone = keeper ? c.info : c.ink;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
      decoration: BoxDecoration(
        color: primary ? c.field : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: primary ? c.line : c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 13,
            height: 18,
            child: CustomPaint(
              painter: _PitchGlyphPainter(
                code,
                c.strong,
                keeper ? c.info : (primary ? c.accent : c.secondary),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            code,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: .3,
              color: primary ? tone : c.secondary,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shirt-number plate used next to avatars.
class NumberPlate extends StatelessWidget {
  const NumberPlate(this.number, {super.key});
  final Object number;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      constraints: const BoxConstraints(minWidth: 24),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$number',
        textAlign: TextAlign.center,
        style: board(14, color: c.secondary),
      ),
    );
  }
}

/// Avatar with an optional kit-colored ring, for squads and team lists.
class KitAvatar extends StatelessWidget {
  const KitAvatar(
    this.name, {
    super.key,
    this.url,
    this.size = 40,
    this.kit,
    this.keeper = false,
  });
  final String name;
  final String? url;
  final double size;
  final String? kit;
  final bool keeper;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ringColor = kit == null
        ? (keeper ? c.info : null)
        : parseKitColor(kit, fallback: c.strong);
    if (ringColor == null) return PersonAvatar(name, url: url, size: size);
    final visible = needsKitRing(ringColor, c.dark) ? c.secondary : ringColor;
    // The ring lives inside [size] so rows keep their rhythm.
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: visible, width: 2),
      ),
      child: PersonAvatar(name, url: url, size: size - 8),
    );
  }
}

/// The same Kadrodayım mark used on the web rail and launcher.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 48});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/brand/kadrodayim.png',
      width: size,
      height: size,
      semanticLabel: 'Abonman',
      filterQuality: FilterQuality.medium,
    );
  }
}

class _PitchLinesPainter extends CustomPainter {
  const _PitchLinesPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = color;
    // Half a centre circle and the halfway line, cropped by the screen edge.
    final center = Offset(size.width * .88, size.height * .5);
    canvas.drawCircle(center, size.shortestSide * .36, line);
    canvas.drawCircle(center, 3, Paint()..color = color);
    canvas.drawLine(Offset(center.dx, 0), Offset(center.dx, size.height), line);
  }

  @override
  bool shouldRepaint(_PitchLinesPainter old) => old.color != color;
}

/// Faint chalk markings used behind hero areas; purely decorative.
class PitchLines extends StatelessWidget {
  const PitchLines({super.key, this.height = 150});
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _PitchLinesPainter(context.c.line)),
    ),
  );
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter(this.values, this.labels, this.c);
  final List<double> values;
  final List<String> labels;
  final Palette c;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 26;
    final n = values.length;
    Offset point(int i, double fraction) {
      final angle = -math.pi / 2 + 2 * math.pi * i / n;
      return center +
          Offset(math.cos(angle), math.sin(angle)) * radius * fraction;
    }

    Path ring(double f) {
      final p = Path()..moveTo(point(0, f).dx, point(0, f).dy);
      for (var i = 1; i < n; i++) {
        p.lineTo(point(i, f).dx, point(i, f).dy);
      }
      return p..close();
    }

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = c.line;
    for (final f in [.34, .67, 1.0]) {
      canvas.drawPath(ring(f), grid);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(center, point(i, 1), grid);
    }
    final shape = Path()
      ..moveTo(point(0, values[0] / 10).dx, point(0, values[0] / 10).dy);
    for (var i = 1; i < n; i++) {
      shape.lineTo(point(i, values[i] / 10).dx, point(i, values[i] / 10).dy);
    }
    shape.close();
    canvas.drawPath(shape, Paint()..color = c.accent.withValues(alpha: .16));
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = c.accent,
    );
    for (var i = 0; i < n; i++) {
      canvas.drawCircle(
        point(i, values[i] / 10),
        2.8,
        Paint()..color = c.accent,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            fontFamily: 'Barlow',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: c.secondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final at = point(i, 1.0) + (point(i, 1.0) - center) / radius * 14;
      tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.values != values || old.c.dark != c.dark;
}

/// Five-skill radar on the fixed 1–10 scale; the readout stays in the bars.
class SkillRadar extends StatelessWidget {
  const SkillRadar(this.values, this.labels, {super.key, this.size = 168});
  final List<double> values;
  final List<String> labels;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: [
      for (var i = 0; i < values.length; i++)
        '${labels[i]} ${values[i].toStringAsFixed(1).replaceAll('.', ',')}',
    ].join(', '),
    excludeSemantics: true,
    child: SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _RadarPainter(values, labels, context.c)),
    ),
  );
}
