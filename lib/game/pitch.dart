part of 'game.dart';

class _Pitch extends StatelessWidget {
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth;
      final h = math.max(w * 1.44, slots.length > 18 ? 840.0 : 570.0);
      final width = w * .245;
      const height = 52.0;
      return SizedBox(
        height: h,
        width: w,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CustomPaint(
            painter: const _Turf(),
            child: Stack(
              children: [
                for (final p in players)
                  if (slots[p.id] case final Slot slot)
                    Builder(
                      key: ValueKey(p.id),
                      builder: (context) {
                        final color = _color(
                          match['team_${slot.team.toLowerCase()}_color'],
                        );
                        final parts = p.name.trim().split(RegExp(r'\s+'));
                        final name = parts.length > 1
                            ? '${parts.first} ${parts.last.characters.first}.'
                            : parts.first;
                        final label = p.number?.toString() ?? p.position;
                        final active = p.id == selected;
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
                                '${p.name}, ${_team(match, slot.team)}, ${p.position}',
                            selected: active,
                            button: select != null,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: select == null
                                  ? null
                                  : () => select!(p.id),
                              onLongPressMoveUpdate: select == null
                                  ? null
                                  : (details) {
                                      final field =
                                          context.findRenderObject()!.parent
                                              as RenderBox;
                                      final offset = field.globalToLocal(
                                        details.globalPosition,
                                      );
                                      drag(p.id, (
                                        team: slot.team,
                                        x: (offset.dx / w * 100).clamp(
                                          12.5,
                                          87.5,
                                        ),
                                        y: (offset.dy / h * 100).clamp(
                                          6.0,
                                          94.0,
                                        ),
                                      ));
                                    },
                              child: ExcludeSemantics(
                                child: Column(
                                  children: [
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: color,
                                        border: Border.all(
                                          color: active
                                              ? const Color(0xffb8f838)
                                              : Colors.white54,
                                          width: active ? 3 : 1,
                                        ),
                                      ),
                                      child: Center(
                                        child: FittedBox(
                                          child: Text(
                                            label,
                                            style: TextStyle(
                                              fontSize: p.number == null
                                                  ? 11
                                                  : 15,
                                              fontWeight: FontWeight.w700,
                                              color: _contrast(color),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: active
                                                ? const Color(0xffb8f838)
                                                : const Color(0xe00b0f0d),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Text(
                                            name,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              height: 1.2,
                                              color: active
                                                  ? Colors.black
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

class _Turf extends CustomPainter {
  const _Turf();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawColor(const Color(0xff123d2b), BlendMode.srcOver);
    for (int i = 0; i < 12; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(0, i * h / 12, w, h / 12),
        Paint()..color = const Color(0x09000000),
      );
    }
    final chalk = Paint()
      ..color = const Color(0x60e8f5ed)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final dot = Paint()..color = chalk.color;
    final mid = size.center(Offset.zero);
    canvas.drawLine(Offset(8, h / 2), Offset(w - 8, h / 2), chalk);
    canvas.drawCircle(mid, w * .145, chalk);
    canvas.drawCircle(mid, 2.5, dot);
    canvas.drawRect((Offset.zero & size).deflate(8), chalk);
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
