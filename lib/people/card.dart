import 'package:abonman/core.dart';

import 'data.dart';
import 'shared.dart';

class PlayerCard extends StatelessWidget {
  const PlayerCard(
    this.player, {
    super.key,
    required this.showScores,
    this.edit,
  });
  final Json player;
  final bool showScores;
  final VoidCallback? edit;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final votes = player['vote_count'];
    final subtitle = [
      if (player['username'] != null) '@${player['username']}',
      if (player['is_guest'] == true) 'Misafir' else roles[player['role']],
      if (player['dominant_foot'] != null)
        player['dominant_foot'] == 'İkisi'
            ? 'İki ayak'
            : "${player['dominant_foot']} ayak",
    ].join('  ·  ');
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            child: CustomPaint(
              painter: _PitchLine(c.line),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showScores && !player.goalkeeper)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: rating(player['overall']),
                                      style: board(
                                        62,
                                        color: player['overall'] >= 4
                                            ? c.accent
                                            : c.ink,
                                      ),
                                    ),
                                    TextSpan(
                                      text: ' / 5',
                                      style: TextStyle(
                                        color: c.secondary,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 17,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          Text(
                            [
                              if (player['shirt_number'] != null)
                                "#${player['shirt_number']}",
                              ...player.positionsPlayed.map(
                                (e) => positions[e],
                              ),
                            ].join('  ·  '),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    PersonAvatar(
                      player.name,
                      url: player['avatar_url'],
                      size: 90,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player.name,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(subtitle, style: detailText(context)),
              ],
            ),
          ),
          if (showScores && !player.goalkeeper) ...[
            for (final e in attributes.entries) ...[
              const Divider(height: 1, indent: 18, endIndent: 18),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.value,
                        style: TextStyle(fontSize: 15, color: c.secondary),
                      ),
                    ),
                    _Stars(player[e.key]),
                    SizedBox(
                      width: 54,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          rating(player[e.key]),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Text(
                votes > 0
                    ? '$votes maç oyu'
                    : player['overall'] > 0
                    ? 'Başlangıç puanları'
                    : 'Henüz puanlanmadı',
                style: detailText(context),
              ),
            ),
            if (edit != null)
              TextButton.icon(
                onPressed: edit,
                icon: const Icon(LucideIcons.pencil, size: 16),
                label: const Text('Başlangıç puanlarını düzenle'),
              ),
          ],
        ],
      ),
    );
  }
}

class _PitchLine extends CustomPainter {
  const _PitchLine(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final spot = Offset(size.width - 63, size.height / 2);
    canvas.drawLine(Offset(spot.dx, 0), Offset(spot.dx, size.height), p);
    canvas.drawCircle(spot, 57, p);
  }

  @override
  bool shouldRepaint(_PitchLine oldDelegate) => color != oldDelegate.color;
}

class _Stars extends StatelessWidget {
  const _Stars(this.score);
  final num score;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return CustomPaint(
      size: const Size(98, 18),
      painter: _StarMeter(score, c.ink, c.muted),
    );
  }
}

class _StarMeter extends CustomPainter {
  const _StarMeter(this.score, this.fill, this.outline);
  final num score;
  final Color fill, outline;
  @override
  void paint(Canvas canvas, Size size) {
    final star = Path()
      ..moveTo(9, 1)
      ..lineTo(11.5, 6.1)
      ..lineTo(17, 6.8)
      ..lineTo(13, 10.8)
      ..lineTo(14, 16.4)
      ..lineTo(9, 13.8)
      ..lineTo(4, 16.4)
      ..lineTo(5, 10.8)
      ..lineTo(1, 6.8)
      ..lineTo(6.5, 6.1)
      ..close();
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.3;
    final solid = Paint()..color = fill;
    for (int i = 0; i < 5; i++) {
      final fraction = (score - i).clamp(0, 1).toDouble();
      canvas.save();
      canvas.translate(i * 20.0, 0);
      canvas.drawPath(star, border..color = outline);
      if (fraction > 0) {
        canvas.clipRect(Rect.fromLTWH(0, 0, 18 * fraction, 18));
        canvas.drawPath(star, solid);
        canvas.drawPath(star, border..color = fill);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_StarMeter old) =>
      score != old.score || fill != old.fill || outline != old.outline;
}

class RatingsEditor extends StatefulWidget {
  const RatingsEditor(this.player, {super.key});
  final Json player;
  @override
  State<RatingsEditor> createState() => _RatingsEditorState();
}

class _RatingsEditorState extends State<RatingsEditor> {
  late final values = <String, int>{
    for (final key in attributes.keys)
      key: widget.player['initial_ratings']?[key] ?? 0,
  };
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('Başlangıç puanları'),
        Text(
          "${widget.player.name} için her özelliğe 0–5 yıldız ver. Sıfırlamak için seçtiğin yıldıza tekrar dokun. Maç oyları açıklandığında kartta oy ortalamaları görünür.",
          style: TextStyle(color: c.secondary),
        ),
        gap,
        for (final e in attributes.entries)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(e.value),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 1; i <= 5; i++)
                    IconButton(
                      tooltip: '${e.value} $i yıldız',
                      icon: Icon(
                        LucideIcons.star,
                        size: 22,
                        color: i <= values[e.key]! ? c.accent : c.muted,
                      ),
                      onPressed: () => setState(
                        () => values[e.key] = i == values[e.key] ? 0 : i,
                      ),
                    ),
                ],
              ),
            ],
          ),
        gap,
        ActionButton(
          'Puanları kaydet',
          onPressed: () async {
            await db.rpc(
              'rpc_set_initial_player_ratings',
              params: {
                'p_member_id': widget.player['member_id'],
                'p_attributes': Map.of(values),
              },
            );
            if (context.mounted) Navigator.pop(context, true);
          },
        ),
      ],
    );
  }
}
