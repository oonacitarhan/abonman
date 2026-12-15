import 'package:abonman/core.dart';
import 'package:abonman/matches/matches.dart';

import 'card.dart';
import 'data.dart';
import 'shared.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage(
    this.memberId, {
    super.key,
    this.period = activePeriod,
    this.onUpdate,
  });
  final String memberId, period;
  final VoidCallback? onUpdate;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

typedef _Details = ({Json? card, Standings table, List<Json> games});

class _PlayerPageState extends State<PlayerPage> {
  late String period = widget.period;

  Future<_Details> _load(String group) async {
    final id = widget.memberId;
    final (cards, table) = await (
      fetchCards(group, member: id),
      standings(group, period),
    ).wait;
    final rows = await history(group, id, table.period);
    return (card: cards.firstOrNull, table: table, games: rows.toList());
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.memberId;
    final club = context.club;
    return Scaffold(
      appBar: AppBar(title: const Text('Oyuncu kartı')),
      body: SafeArea(
        child: GroupData<_Details>(
          load: _load,
          period: period,
          builder: (data, refresh) {
            final card = data.card;
            if (card == null) {
              return EmptyView(
                'Oyuncu bulunamadı',
                detail: 'Bu oyuncu artık grupta olmayabilir.',
                action: TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('Geri dön'),
                ),
              );
            }
            final table = data.table;
            final stats = table.players
                .where((p) => p['member_id'] == id)
                .firstOrNull;
            final pairs = table.duos
                .where((pair) => pair.hasPlayer(id))
                .toList();
            final games = data.games;
            return ListView(
              padding: pagePadding,
              physics: listPhysics,
              children: [
                PlayerCard(
                  card,
                  showScores: club.enabled('attribute_cards'),
                  edit: club.isAdmin
                      ? () async {
                          final saved = await sheet<bool>(
                            context,
                            RatingsEditor(card),
                          );
                          if (!mounted || saved != true) return;
                          widget.onUpdate?.call();
                          await refresh();
                        }
                      : null,
                ),
                sectionGap,
                SectionTitle('İstatistik'),
                gap,
                SeasonMenu(table, (next) => setState(() => period = next)),
                gap,
                if (stats != null && stats['matches_played'] > 0)
                  _Numbers(stats)
                else
                  EmptyView(
                    'Bu dönemde oynanmış maç yok',
                    action: table.period == null
                        ? null
                        : TextButton(
                            onPressed: () => setState(() => period = allTime),
                            child: const Text('Tüm zamanları göster'),
                          ),
                  ),
                if (games.isNotEmpty) ...[
                  sectionGap,
                  SectionTitle('Maç geçmişi'),
                  for (final game in games) _MatchResult(game, id),
                  if (stats != null &&
                      games.length < stats['matches_played'] &&
                      games.length % historyBatch == 0)
                    ActionButton(
                      'Önceki maçları göster',
                      secondary: true,
                      onPressed: () async {
                        final page = await history(
                          club.id,
                          id,
                          table.period,
                          offset: games.length,
                        );
                        if (mounted && page.isNotEmpty) {
                          setState(() => games.addAll(page));
                        }
                      },
                    ),
                ],
                if (pairs.isNotEmpty) ...[
                  sectionGap,
                  SectionTitle('En iyi ikililer'),
                  Text(
                    'En az iki maç aynı takımda oynayanlar',
                    style: detailText(context),
                  ),
                  for (final duo in pairs.take(5))
                    _Partner(duo, id, table.period ?? allTime),
                ],
                if (stats != null &&
                    club.enabled('reliability') &&
                    stats['attendance_rate'] != null) ...[
                  sectionGap,
                  SectionTitle('Katılım'),
                  gap,
                  Panel(
                    child: _Metrics({
                      'Katılım': '%${rating(stats['attendance_rate'])}',
                      'Geç iptal': stats['late_cancels'],
                      'Gelmedi': stats['no_shows'],
                    }),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers(this.stats);
  final Json stats;
  @override
  Widget build(BuildContext context) {
    final club = context.club;
    final scores = (stats['rating_form'] as List).cast<num>();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Metrics({
            'Maç': stats['matches_played'],
            'Galibiyet': stats['wins'],
            'Kazanma': '%${rating(stats['win_rate'])}',
          }),
          const Divider(height: 28),
          _Metrics({
            'Gol': stats['goals'],
            if (club.enabled('assists')) 'Asist': stats['assists'],
            if (club.enabled('voting')) 'MVP': stats['mvps'],
          }),
          if (stats['recent_form'].isNotEmpty) ...[
            const Divider(height: 28),
            Text('Son maçlar · ${stats.record}', style: detailText(context)),
            gap,
            ResultMarks(stats['recent_form']),
          ],
          if (club.enabled('voting') && scores.isNotEmpty) ...[
            const Divider(height: 28),
            Text(
              "Son puanlar · Ortalama ${rating(stats['avg_rating'])} / 5",
              style: detailText(context),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 14,
              children: [
                for (final score in scores)
                  Text(rating(score), style: board(22)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics(this.values);
  final Json values;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final e in values.entries)
        Expanded(
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(e.value.toString(), style: board(28)),
              ),
              Text(
                e.key,
                style: detailText(context),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
    ],
  );
}

class _Partner extends StatelessWidget {
  const _Partner(this.duo, this.id, this.period);
  final Json duo;
  final String id, period;
  @override
  Widget build(BuildContext context) {
    final side = duo['member_a_id'] == id ? 'b' : 'a';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(duo['member_${side}_name']),
      subtitle: Text(
        "${duo['matches_together']} maç · ${duo.record}",
        style: detailText(context),
      ),
      trailing: Text("%${rating(duo['win_rate'])}", style: board(23)),
      onTap: () => push<void>(
        context,
        PlayerPage(duo['member_${side}_id'], period: period),
      ),
    );
  }
}

class _MatchResult extends StatelessWidget {
  const _MatchResult(this.game, this.id);
  final Json game;
  final String id;
  @override
  Widget build(BuildContext context) {
    final result = outcome(game);
    final when = turkeyTime(DateTime.parse(game['kickoff_at']));
    final events = (game['match_goals'] as List).cast<Json>();
    final goals = events.where((g) => g['scorer_member_id'] == id).length;
    final assists = events.where((g) => g['assist_member_id'] == id).length;
    final summary = [
      DateFormat('d MMM y', 'tr_TR').format(when),
      if (goals > 0) '$goals gol',
      if (assists > 0 && context.club.enabled('assists')) '$assists asist',
    ].join(' · ');
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: result == null ? null : ResultMarks([result]),
          title: Text(
            "${game['team_a_name']} – ${game['team_b_name']}",
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(summary, style: detailText(context)),
          trailing: Text(
            "${game['score_a'] ?? '—'} – ${game['score_b'] ?? '—'}",
            style: board(24),
          ),
          onTap: () => push<void>(context, MatchPage(game['id'])),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
