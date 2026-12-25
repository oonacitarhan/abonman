part of 'game.dart';

class _Pitch extends StatefulWidget {
  const _Pitch(
    this.match,
    this.players,
    this.slots,
    this.contributions,
    this.ratings,
    this.selected,
    this.select,
    this.drag,
  );
  final Json match;
  final List<Footballer> players;
  final Map<String, Slot> slots;
  final Map<String, _Tally> contributions;
  final Map<String, double> ratings;
  final String? selected;
  final ValueChanged<String>? select;
  final void Function(String, Slot) drag;

  @override
  State<_Pitch> createState() => _PitchState();
}

const _pitchGround = Color(0xff181e1f);
const _pitchInk = Color(0xfff2f6f3);

class _PitchState extends State<_Pitch> {
  ({String id, Slot origin, double unit, double edge})? _drag;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final editable = widget.select != null;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final diameter = (width * .116).clamp(38.0, 54.0);
        final labelSize = width >= 480 ? 17.0 : 15.0;
        final scaler = MediaQuery.textScalerOf(context)
            .clamp(maxScaleFactor: 1.3);
        final ratingHeight = scaler.scale(width >= 480 ? 19 : 16) + 4;
        final baseHeight = diameter + scaler.scale(labelSize) * 1.2;
        final playerHeight =
            baseHeight + (widget.ratings.isEmpty ? 7 : ratingHeight);

        // Crop the empty space beyond both keepers. Preserve the saved percentage
        // positions and let tighter rows add height, even without match events.
        var edge = 10.0;
        var gap = 10.0;
        final slots = widget.slots.values;
        for (final slot in slots) {
          edge = math.min(edge, math.min(slot.y, 100 - slot.y));
          for (final other in slots) {
            final delta = other.y - slot.y;
            if (delta >= 5 && (other.x - slot.x).abs() < 25) {
              gap = math.min(gap, delta);
            }
          }
        }
        // Hold the pitch still while a player is being dragged across rows.
        edge = _drag?.edge ?? edge;
        final unit =
            _drag?.unit ?? math.max(width * .018, (playerHeight + 9) / gap);
        final height = (100 - 2 * edge) * unit + playerHeight + 12;

        Widget player(Footballer p, Slot slot) {
          final active = p.id == widget.selected;
          final dragging = p.id == _drag?.id;
          final stats = widget.contributions[p.id];
          final rating = widget.ratings[p.id];
          final description = [
            if (rating != null) 'Maç puanı ${_number(rating)}',
            if (stats != null) _contributions(stats, assists: true),
          ].join(' · ');
          final kit = _color(
            widget.match['team_${slot.team.toLowerCase()}_color'] as String?,
          );
          var column = 38.0;
          for (final other in slots) {
            if ((other.y - slot.y).abs() >= 5 || other.x == slot.x) continue;
            column = math.min(column, (other.x - slot.x).abs());
          }
          final cellWidth = math.min(
            width,
            math.max(48.0, width * column / 100 - 5),
          );
          final token = _PitchPlayer(
            player: p,
            stats: stats,
            rating: rating,
            ratingHeight: ratingHeight,
            kit: kit,
            cellWidth: cellWidth,
            diameter: math.min(diameter, cellWidth / 1.7),
            labelSize: labelSize,
            scaler: scaler,
            highlighted: active || dragging,
            swapTarget:
                widget.selected != null && !active && editable && _drag == null,
          );
          return Positioned(
            key: ValueKey(p.id),
            left: (width * slot.x / 100 - cellWidth / 2).clamp(
              0.0,
              width - cellWidth,
            ),
            top: (6 + (slot.y - edge) * unit).clamp(0.0, height - playerHeight),
            width: cellWidth,
            height: rating == null ? baseHeight + 7 : playerHeight,
            child: Semantics(
              label: [
                p.name,
                _team(widget.match, slot.team),
                p.position,
                if (p.number != null) '${p.number} numara',
                if (description.isNotEmpty) description,
              ].join(', '),
              selected: active,
              button: editable,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: !editable
                    ? null
                    : () {
                        unawaited(HapticFeedback.selectionClick());
                        widget.select!(p.id);
                      },
                onLongPressStart: !editable
                    ? null
                    : (_) {
                        unawaited(HapticFeedback.mediumImpact());
                        setState(
                          () => _drag = (
                            id: p.id,
                            origin: slot,
                            unit: unit,
                            edge: edge,
                          ),
                        );
                      },
                onLongPressMoveUpdate: !editable
                    ? null
                    : (details) {
                        final drag = _drag;
                        if (drag == null || drag.id != p.id) return;
                        final delta = details.offsetFromOrigin;
                        widget.drag(p.id, (
                          team: drag.origin.team,
                          x: (drag.origin.x + delta.dx * 100 / width).clamp(
                            12.5,
                            87.5,
                          ),
                          y: (drag.origin.y + delta.dy / drag.unit).clamp(
                            7.0,
                            93.0,
                          ),
                        ));
                      },
                onLongPressEnd: !editable ? null : (_) => _endDrag(p.id),
                onLongPressCancel: !editable ? null : () => _endDrag(p.id),
                child: ExcludeSemantics(
                  child: AnimatedScale(
                    scale: reduceMotion
                        ? 1.0
                        : dragging
                        ? 1.12
                        : active
                        ? 1.06
                        : 1.0,
                    duration: const Duration(milliseconds: 160),
                    curve: const Cubic(0.23, 1, 0.32, 1),
                    child: Tooltip(
                      message: rating != null
                          ? '${p.name} · $description'
                          : description.isEmpty
                          ? p.name
                          : description,
                      triggerMode: editable
                          ? TooltipTriggerMode.manual
                          : TooltipTriggerMode.tap,
                      child: token,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return SizedBox(
          height: height,
          width: width,
          child: CustomPaint(
            painter: const _Turf(),
            child: Stack(
              children: [
                for (final p in widget.players)
                  if (widget.slots[p.id] case final slot?) player(p, slot),
              ],
            ),
          ),
        );
      },
    );
  }

  void _endDrag(String id) {
    if (_drag?.id == id) setState(() => _drag = null);
  }
}

class _PitchPlayer extends StatelessWidget {
  const _PitchPlayer({
    required this.player,
    required this.stats,
    required this.rating,
    required this.ratingHeight,
    required this.kit,
    required this.cellWidth,
    required this.diameter,
    required this.labelSize,
    required this.scaler,
    required this.highlighted,
    required this.swapTarget,
  });

  final Footballer player;
  final _Tally? stats;
  final double? rating;
  final double ratingHeight;
  final Color kit;
  final double cellWidth, diameter, labelSize;
  final TextScaler scaler;
  final bool highlighted, swapTarget;

  @override
  Widget build(BuildContext context) {
    final parts = player.name.trim().split(RegExp(r'\s+'));
    final name = parts.length > 1
        ? '${parts.first.characters.first}. ${parts.last}'
        : parts.first;
    final border = highlighted
        ? const Color(0xffb8f838)
        : swapTarget
        ? const Color(0xff92b85b)
        : player.keeper
        ? const Color(0xff56b4e9)
        : needsKitRing(kit, true)
        ? const Color(0xffa4b5ac)
        : kit;
    final tally = stats ?? _zero;
    final badgeSize = math.min(24.0, diameter * (rating == null ? .46 : .44));
    // Leave the face clear when a second circle carries a count in a narrow row.
    final repeated = tally.goals > 1 || tally.assists > 1;
    final portraitLeft = math.min(
      (cellWidth - diameter) / 2,
      cellWidth - diameter - (repeated ? badgeSize * 1.25 : 0) - 2,
    );
    final badgeLeft = portraitLeft + diameter - badgeSize * .48;
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: diameter + (rating == null ? 0 : ratingHeight - 4),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: portraitLeft,
                top: 0,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: diameter,
                  height: diameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: kit,
                    border: Border.all(
                      color: border,
                      width: highlighted ? 3 : 1.8,
                    ),
                  ),
                  child: PersonAvatar(
                    player.name,
                    url: player.avatarUrl,
                    size: diameter - 4,
                    fallbackColor: kit,
                  ),
                ),
              ),
              if (tally.goals > 0)
                Positioned(
                  left: badgeLeft,
                  top: 0,
                  child: _PitchBadge(
                    count: tally.goals,
                    size: badgeSize,
                    goal: true,
                  ),
                ),
              if (tally.assists > 0)
                Positioned(
                  left: badgeLeft,
                  bottom: rating == null ? 0 : ratingHeight - 1,
                  child: _PitchBadge(
                    count: tally.assists,
                    size: badgeSize,
                    goal: false,
                  ),
                ),
              if (rating case final score?)
                Positioned(
                  left:
                      (portraitLeft +
                              (diameter - _MatchRating.width(ratingHeight)) / 2)
                          .clamp(
                            0.0,
                            math.max(
                              0.0,
                              cellWidth - _MatchRating.width(ratingHeight),
                            ),
                          ),
                  bottom: 0,
                  child: _MatchRating(score, height: ratingHeight),
                ),
            ],
          ),
        ),
        SizedBox(height: rating == null ? 7 : 4),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: cellWidth * scaler.scale(labelSize) / 13,
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (player.number != null)
                      TextSpan(
                        text: '${player.number} ',
                        style: const TextStyle(
                          color: Color(0xffb3bdb9),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    TextSpan(text: name),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                textScaler: scaler,
                style: TextStyle(
                  fontSize: labelSize,
                  fontWeight: FontWeight.w700,
                  height: 1.18,
                  color: highlighted ? const Color(0xffb8f838) : _pitchInk,
                  backgroundColor: _pitchGround,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MatchRating extends StatelessWidget {
  const _MatchRating(this.rating, {required this.height});
  final double rating;
  final double height;

  static double width(double height) => height * 1.65;

  @override
  Widget build(BuildContext context) {
    // Pick the band from the same rounded value the player sees.
    final value = _number(rating);
    final color = switch (rating) {
      >= 8 => const Color(0xff007789),
      >= 7 => const Color(0xff087c3d),
      >= 6.5 => const Color(0xff916900),
      >= 6 => const Color(0xffb64a00),
      _ => const Color(0xffb23836),
    };
    return Container(
      width: width(height),
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          semanticsLabel: 'Maç puanı $value',
          style: board(height * .85, color: Colors.white),
        ),
      ),
    );
  }
}

class _PitchBadge extends StatelessWidget {
  const _PitchBadge({
    required this.count,
    required this.size,
    required this.goal,
  });
  final int count;
  final double size;
  final bool goal;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: size,
      width: count > 1 ? size * 1.73 : size,
      child: Stack(
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _pitchInk,
              border: Border.all(color: _pitchGround),
            ),
            alignment: Alignment.center,
            child: goal
                ? CustomPaint(
                    size: Size.square(size * .79),
                    painter: const _Football(_pitchGround),
                  )
                : Icon(
                    LucideIcons.sportShoe,
                    color: _pitchGround,
                    size: size * .78,
                  ),
          ),
          if (count > 1)
            Positioned(
              right: 0,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: _pitchGround,
                  shape: BoxShape.circle,
                  border: Border.all(color: _pitchInk, width: 1.3),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$count',
                    style: board(size * .85, color: _pitchInk),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ContributionIcons extends StatelessWidget {
  const _ContributionIcons(this.stats, {required this.editable});

  final _Tally stats;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final color = context.c.ink;
    const size = 21.0;
    final style = board(size, color: color);
    final label = _contributions(stats, assists: true);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        // Keep taps and long presses available for swapping and moving players.
        triggerMode: editable
            ? TooltipTriggerMode.manual
            : TooltipTriggerMode.tap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (stats.goals > 0) ...[
              CustomPaint(size: Size.square(size), painter: _Football(color)),
              const SizedBox(width: 3),
              Text('${stats.goals}', style: style),
            ],
            if (stats.goals > 0 && stats.assists > 0) const SizedBox(width: 14),
            if (stats.assists > 0) ...[
              Icon(LucideIcons.sportShoe, color: color, size: size + 2),
              const SizedBox(width: 3),
              Text('${stats.assists}', style: style),
            ],
          ],
        ),
      ),
    );
  }
}

class _Football extends CustomPainter {
  const _Football(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 24);
    final ink = Paint()..color = color;
    final seam = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7;
    canvas.drawCircle(Offset.zero, 10.6, seam);
    const step = 2 * math.pi / 5;
    final centre = Path()
      ..addPolygon([
        for (var i = 0; i < 5; i++)
          Offset.fromDirection(i * step - math.pi / 2, 4.6),
      ], true);
    canvas.drawPath(centre, ink);
    final panel = Path()
      ..moveTo(-4, -9.7)
      ..lineTo(0, -7)
      ..lineTo(4, -9.7)
      ..close();
    for (var i = 0; i < 5; i++) {
      canvas.drawLine(const Offset(0, -4), const Offset(0, -8), seam);
      canvas.drawPath(panel, ink);
      canvas.rotate(step);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Football oldDelegate) => oldDelegate.color != color;
}

class _Turf extends CustomPainter {
  const _Turf();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = _pitchGround);
    final chalk = Paint()
      ..color = const Color(0x52eef3f1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawRect(rect.deflate(.9), chalk);
    canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), chalk);
    canvas.drawCircle(size.center(Offset.zero), w * .17, chalk);
    for (int i = 0; i < 2; i++) {
      canvas.save();
      if (i == 1) {
        canvas.translate(w, h);
        canvas.rotate(math.pi);
      }
      canvas.drawRect(Rect.fromLTWH(w * .295, .9, w * .41, w * .115), chalk);
      canvas.drawRect(Rect.fromLTWH(w * .405, .9, w * .19, w * .05), chalk);
      canvas.drawArc(
        Rect.fromCircle(center: Offset(w / 2, w * .055), radius: w * .115),
        math.pi / 5.5,
        math.pi * (1 - 2 / 5.5),
        false,
        chalk,
      );
      for (final x in [0.0, w]) {
        canvas.drawArc(
          Rect.fromCircle(center: Offset(x, 0), radius: w * .025),
          x == 0 ? 0 : math.pi / 2,
          math.pi / 2,
          false,
          chalk,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Turf oldDelegate) => false;
}
