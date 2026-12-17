part of 'game.dart';

class _Pitch extends StatefulWidget {
  const _Pitch(
    this.match,
    this.players,
    this.slots,
    this.selected,
    this.select,
    this.drag,
  );
  final Json match;
  final List<Footballer> players;
  final Map<String, Slot> slots;
  final String? selected;
  final ValueChanged<String>? select;
  final void Function(String, Slot) drag;

  @override
  State<_Pitch> createState() => _PitchState();
}

class _PitchState extends State<_Pitch> {
  String? _draggingId;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = math.max(w * 1.44, widget.slots.length > 18 ? 840.0 : 570.0);
        final width = w * .245;
        const height = 56.0;
        return SizedBox(
          height: h,
          width: w,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: CustomPaint(
              painter: const _Turf(),
              child: Stack(
                children: [
                  for (final p in widget.players)
                    if (widget.slots[p.id] case final Slot slot)
                      Builder(
                        key: ValueKey(p.id),
                        builder: (context) {
                          final color = _color(
                            widget.match['team_${slot.team.toLowerCase()}_color']
                                as String?,
                          );
                          final darkKit = needsKitRing(color, true);
                          final parts = p.name.trim().split(RegExp(r'\s+'));
                          final name = parts.length > 1
                              ? '${parts.first} ${parts.last.characters.first}.'
                              : parts.first;
                          final label = p.number?.toString() ?? p.position;
                          final active = p.id == widget.selected;
                          final dragging = p.id == _draggingId;
                          final swapTarget =
                              widget.selected != null &&
                              widget.selected != p.id &&
                              widget.select != null &&
                              _draggingId == null;
                          final borderColor = active || dragging
                              ? const Color(0xffb8f838)
                              : p.keeper
                              ? const Color(0xff56b4e9)
                              : darkKit
                              ? const Color(0xffa4b5ac)
                              : Colors.white54;
                          final borderWidth = active || dragging
                              ? 2.8
                              : p.keeper
                              ? 2.2
                              : darkKit
                              ? 1.5
                              : 1.0;
                          final scale = reduceMotion
                              ? 1.0
                              : dragging
                              ? 1.14
                              : active
                              ? 1.06
                              : 1.0;

                          return Positioned(
                            left: (w * slot.x / 100 - width / 2).clamp(
                              0.0,
                              w - width,
                            ),
                            top: (h * slot.y / 100 - height / 2).clamp(
                              0.0,
                              h - height,
                            ),
                            width: width,
                            height: height,
                            child: Semantics(
                              label:
                                  '${p.name}, ${_team(widget.match, slot.team)}, ${p.position}',
                              selected: active,
                              button: widget.select != null,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.select == null
                                    ? null
                                    : () {
                                        unawaited(
                                          HapticFeedback.selectionClick(),
                                        );
                                        widget.select!(p.id);
                                      },
                                onLongPressStart: widget.select == null
                                    ? null
                                    : (_) {
                                        unawaited(
                                          HapticFeedback.mediumImpact(),
                                        );
                                        setState(() => _draggingId = p.id);
                                      },
                                onLongPressMoveUpdate: widget.select == null
                                    ? null
                                    : (details) {
                                        final parent = context
                                            .findRenderObject()
                                            ?.parent;
                                        if (parent is! RenderBox) return;
                                        final offset = parent.globalToLocal(
                                          details.globalPosition,
                                        );
                                        widget.drag(p.id, (
                                          team: slot.team,
                                          x: (offset.dx / w * 100).clamp(
                                            12.5,
                                            87.5,
                                          ),
                                          y: (offset.dy / h * 100).clamp(
                                            7.0,
                                            93.0,
                                          ),
                                        ));
                                      },
                                onLongPressEnd: widget.select == null
                                    ? null
                                    : (_) {
                                        if (_draggingId == p.id) {
                                          setState(() => _draggingId = null);
                                        }
                                      },
                                onLongPressCancel: () {
                                  if (_draggingId == p.id) {
                                    setState(() => _draggingId = null);
                                  }
                                },
                                child: ExcludeSemantics(
                                  child: AnimatedScale(
                                    scale: scale,
                                    duration: const Duration(milliseconds: 160),
                                    curve: const Cubic(0.23, 1, 0.32, 1),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 160,
                                          ),
                                          curve: const Cubic(0.23, 1, 0.32, 1),
                                          width: 33,
                                          height: 33,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: color,
                                            border: Border.all(
                                              color: swapTarget
                                                  ? const Color(0xffb8f838)
                                                        .withValues(alpha: 0.65)
                                                  : borderColor,
                                              width: swapTarget
                                                  ? 1.8
                                                  : borderWidth,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(
                                                  alpha: dragging ? 0.56 : 0.38,
                                                ),
                                                blurRadius: dragging ? 12 : 5,
                                                offset: Offset(
                                                  0,
                                                  dragging ? 5 : 2,
                                                ),
                                              ),
                                              if (active || dragging)
                                                BoxShadow(
                                                  color: const Color(0xffb8f838)
                                                      .withValues(alpha: 0.34),
                                                  blurRadius: dragging ? 10 : 7,
                                                  spreadRadius: 1.5,
                                                ),
                                            ],
                                          ),
                                          child: Center(
                                            child: FittedBox(
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 3,
                                                    ),
                                                child: Text(
                                                  label,
                                                  style: TextStyle(
                                                    fontSize: p.number == null
                                                        ? 11
                                                        : 15,
                                                    fontWeight: FontWeight.w700,
                                                    color: _contrast(color),
                                                    fontFeatures: const [
                                                      FontFeature.tabularFigures(),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Expanded(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1.5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: active || dragging
                                                    ? const Color(0xffb8f838)
                                                    : const Color(0xe60b0f0d),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                border:
                                                    p.keeper &&
                                                        !active &&
                                                        !dragging
                                                    ? Border.all(
                                                        color:
                                                            const Color(
                                                              0xff56b4e9,
                                                            ).withValues(
                                                              alpha: 0.65,
                                                            ),
                                                        width: 0.8,
                                                      )
                                                    : null,
                                              ),
                                              child: Text(
                                                name,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  height: 1.15,
                                                  color: active || dragging
                                                      ? const Color(0xff0b0f0d)
                                                      : Colors.white,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Turf extends CustomPainter {
  const _Turf();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment.center,
          radius: 0.92,
          colors: [Color(0xff154632), Color(0xff123d2b), Color(0xff0f3223)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(rect),
    );
    for (int i = 0; i < 12; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(0, i * h / 12, w, h / 12),
        Paint()..color = const Color(0x09000000),
      );
    }
    final chalk = Paint()
      ..color = const Color(0x6be8f5ed)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final dot = Paint()..color = chalk.color;
    final mid = size.center(Offset.zero);
    canvas.drawLine(Offset(8, h / 2), Offset(w - 8, h / 2), chalk);
    canvas.drawCircle(mid, w * .145, chalk);
    canvas.drawCircle(mid, 2.5, dot);
    canvas.drawRect(rect.deflate(8), chalk);
    for (int i = 0; i < 2; i++) {
      canvas.save();
      if (i == 1) {
        canvas.translate(w, h);
        canvas.rotate(math.pi);
      }
      canvas.drawRect(Rect.fromLTWH(w * .23, 8, w * .54, w * .20), chalk);
      canvas.drawRect(Rect.fromLTWH(w * .36, 8, w * .28, w * .08), chalk);
      canvas.drawRect(Rect.fromLTWH(w * .42, 2, w * .16, 6), chalk);
      canvas.drawCircle(Offset(w / 2, 8 + w * .15), 2, dot);
      canvas.drawArc(
        Rect.fromCircle(center: Offset(w / 2, 8 + w * .15), radius: w * .10),
        math.pi / 6,
        math.pi * 2 / 3,
        false,
        chalk,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Turf oldDelegate) => false;
}
