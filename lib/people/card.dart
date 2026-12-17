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
    final votes = (player['vote_count'] as num?)?.toInt() ?? 0;
    final overall = player['overall'] as num?;
    final hasOverall = overall != null && overall > 0;
    final keeper = player.goalkeeper;
    final posCodes = player.positionsPlayed.join(' · ');
    final posNames = player.positionsPlayed
        .map((e) => positions[e])
        .whereType<String>()
        .join(' · ');
    final shirt = player['shirt_number'];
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
              painter: _PitchArc(c.line),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showScores && !keeper) ...[
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: hasOverall
                                          ? ratingFixed(overall)
                                          : '—',
                                      style: board(
                                        60,
                                        color: hasOverall && overall >= 8
                                            ? c.accent
                                            : hasOverall
                                            ? c.ink
                                            : c.muted,
                                      ),
                                    ),
                                    TextSpan(
                                      text: ' / 10',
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
                            if (posNames.isNotEmpty)
                              Text(
                                posNames,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: detailText(context),
                              ),
                          ] else if (posNames.isNotEmpty)
                            Text(
                              posNames,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 16,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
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
                if (posCodes.isNotEmpty || shirt != null) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (posCodes.isNotEmpty)
                        _CardPill(
                          posCodes,
                          background: keeper ? c.tint(c.info) : c.field,
                          border: keeper
                              ? c.info.withValues(alpha: 0.35)
                              : c.line,
                          foreground: keeper ? c.info : c.secondary,
                        ),
                      if (shirt != null)
                        _CardPill(
                          '#$shirt',
                          background: c.field,
                          border: c.strong,
                          foreground: c.ink,
                          tabular: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  player.name,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle, style: detailText(context)),
                  ),
              ],
            ),
          ),
          if (showScores && !keeper) ...[
            for (final e in attributes.entries) ...[
              const Divider(height: 1, indent: 18, endIndent: 18),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: TenPointBar(
                  value: _skillValue(player[e.key]),
                  label: e.value,
                  decimals: 2,
                  height: 7,
                ),
              ),
            ],
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    votes > 0
                        ? '$votes maç oyu'
                        : hasOverall
                        ? 'Başlangıç puanları'
                        : 'Henüz puanlanmadı',
                    style: detailText(context),
                  ),
                  if (edit != null && votes > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Kartta maç oyları görünür; başlangıç puanları yalnızca oysuz oyuncular için kullanılır.',
                        style: detailText(context).copyWith(color: c.muted),
                      ),
                    ),
                ],
              ),
            ),
            if (edit != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: edit,
                    icon: const Icon(LucideIcons.pencil, size: 16),
                    label: const Text('Başlangıç puanlarını düzenle'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static double? _skillValue(Object? raw) {
    if (raw is! num || raw <= 0) return null;
    return raw.toDouble();
  }
}

class _CardPill extends StatelessWidget {
  const _CardPill(
    this.text, {
    required this.background,
    required this.border,
    required this.foreground,
    this.tabular = false,
  });

  final String text;
  final Color background;
  final Color border;
  final Color foreground;
  final bool tabular;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: border),
    ),
    child: Text(
      text,
      style: tabular
          ? board(14, color: foreground)
          : TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: foreground,
            ),
    ),
  );
}

/// Clean centered half-pitch center-circle watermark behind the PlayerCard header.
class _PitchArc extends CustomPainter {
  const _PitchArc(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final fill = Paint()..color = color;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.height * 0.44).clamp(28.0, 56.0);
    canvas.drawLine(
      Offset(center.dx, 0),
      Offset(center.dx, size.height),
      stroke,
    );
    canvas.drawCircle(center, radius, stroke);
    canvas.drawCircle(center, 2.5, fill);
  }

  @override
  bool shouldRepaint(_PitchArc oldDelegate) => color != oldDelegate.color;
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
      key: ((widget.player['initial_ratings']?[key] as num?) ?? 0)
          .round()
          .clamp(0, 10),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final votes = (widget.player['vote_count'] as num?)?.toInt() ?? 0;
    final hasAny = values.values.any((v) => v > 0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Başlangıç puanları',
          trailing: hasAny
              ? TextButton(
                  onPressed: () => setState(() {
                    for (final key in values.keys) {
                      values[key] = 0;
                    }
                  }),
                  style: TextButton.styleFrom(
                    foregroundColor: c.secondary,
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Sıfırla'),
                )
              : null,
        ),
        const SizedBox(height: 4),
        Text(
          '${widget.player.name} için her özelliğe 1–10 arası puan ver. Sıfırlamak için seçili puana tekrar dokun.',
          style: TextStyle(color: c.secondary),
        ),
        if (votes > 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.field,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.info, size: 16, color: c.secondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bu oyuncunun $votes maç oyu var; maç oyları kartta başlangıç puanlarının yerine geçer.',
                    style: detailText(context),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        for (final e in attributes.entries) ...[
          TenPointPicker(
            label: e.value,
            value: values[e.key] == 0 ? null : values[e.key],
            onChanged: (selected) => setState(
              () => values[e.key] = selected == values[e.key] ? 0 : selected,
            ),
          ),
          const SizedBox(height: 14),
        ],
        const SizedBox(height: 4),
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
