import 'package:abonman/core.dart';
import 'package:abonman/locker/locker.dart';

import 'data.dart';
import 'player.dart';
import 'rank.dart';
import 'shared.dart';

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});
  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  String period = activePeriod;
  TableKind table = TableKind.results;
  String? metric;
  bool mine = false, minimumThree = false, searchOpen = false;
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      if (searchOpen) {
        search.clear();
        searchOpen = false;
      } else {
        searchOpen = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final club = context.club;
    final assists = club.enabled('assists');
    final tabs = [
      TableKind.results,
      TableKind.scoring,
      if (club.enabled('voting')) TableKind.voting,
      TableKind.pair,
      if (club.enabled('reliability')) TableKind.reliability,
    ];
    final kind = tabs.contains(table) ? table : TableKind.results;
    final options = kind.metrics(assists);
    final sort = options.containsKey(metric) ? metric! : options.keys.first;
    final duo = kind == TableKind.pair;

    return GroupData<Standings>(
      load: (id) => standings(id, period),
      period: period,
      loadingKind: LoadingKind.stats,
      builder: (data, refresh) {
        final players = data.players
            .where((p) => p['matches_played'] > 0)
            .length;
        final goals = data.players.fold<int>(
          0,
          (total, p) => total + (p['goals'] as int),
        );
        final rows = rankTable(
          data,
          kind,
          sort,
          query: search.text,
          partner: mine ? club.memberId : null,
          minimumThree: minimumThree,
          assists: assists,
        );
        void select(String next) => setState(() => period = next);
        final showFilterChip =
            duo || (data.completed >= 3 && kind != TableKind.reliability);
        final legend = duo
            ? 'En az 2 maç aynı takımda · Kıyaslamak için dokun'
            : kind == TableKind.reliability
            ? 'Geç iptal ve gelmeme oranı düşürür.'
            : kind == TableKind.results
            ? 'G Galibiyet · B Beraberlik · M Mağlubiyet'
            : kind == TableKind.voting
            ? 'Puanlar 10 üzerinden hesaplanır.'
            : null;
        final minigamesOn = club.enabled('minigames');
        final c = context.c;
        return ListView.builder(
          physics: listPhysics,
          padding: pagePadding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHead(
                    'İstatistik',
                    subtitle:
                        '${data.completed} maç  ·  $players oyuncu  ·  $goals gol',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (minigamesOn)
                          IconButton(
                            tooltip: 'Soyunma Odası',
                            icon: const Icon(LucideIcons.gamepad2, size: 20),
                            onPressed: () =>
                                push<void>(context, const LockerPage()),
                          ),
                        if (data.completed > 0)
                          IconButton(
                            tooltip: searchOpen
                                ? 'Aramayı kapat'
                                : 'Oyuncu ara',
                            icon: Icon(
                              searchOpen ? LucideIcons.x : LucideIcons.search,
                              size: 20,
                            ),
                            onPressed: _toggleSearch,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (searchOpen || search.text.isNotEmpty) ...[
                    PlayerSearch(
                      search,
                      () => setState(() {}),
                      hint: 'Oyuncu ara',
                      autofocus: true,
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(child: SeasonMenu(data, select, compact: true)),
                      if (data.completed > 0) ...[
                        const SizedBox(width: 8),
                        SortMenu(
                          options,
                          sort,
                          (key) => setState(() => metric = key),
                        ),
                      ],
                    ],
                  ),
                  if (data.completed > 0) ...[
                    const SizedBox(height: 8),
                    PressableScale(
                      child: Material(
                        color: c.field,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: c.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => push<void>(
                            context,
                            SeasonWrappedPage(seasonId: data.period),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.sparkles,
                                  size: 16,
                                  color: c.accent,
                                ),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    'Sezon Özeti',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  'Kartı gör',
                                  style: detailText(context).copyWith(
                                    color: c.accent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  LucideIcons.chevronRight,
                                  size: 16,
                                  color: c.accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    RankingOptions<TableKind>(
                      options: {for (final tab in tabs) tab: tab.label},
                      selected: kind,
                      onSelected: (tab) => setState(() {
                        table = tab;
                        metric = null;
                      }),
                    ),
                    if (legend != null || showFilterChip)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 8),
                        child: Row(
                          children: [
                            if (legend != null)
                              Expanded(
                                child: Text(legend, style: detailText(context)),
                              )
                            else
                              const Spacer(),
                            if (duo)
                              QuickFilter(
                                'Benim ikililerim',
                                mine,
                                () => setState(() => mine = !mine),
                              )
                            else if (data.completed >= 3 &&
                                kind != TableKind.reliability)
                              QuickFilter(
                                'En az 3 maç',
                                minimumThree,
                                () => setState(
                                  () => minimumThree = !minimumThree,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                  if (!duo && data.completed > 0 && rows.length >= 3)
                    _Podium(rows, sort, data.period ?? allTime),
                ],
              );
            }
            if (data.completed == 0) {
              return EmptyView(
                'Bu dönemde tamamlanan maç yok',
                art: EmptyArt.stats,
                detail: 'İlk maçın skoru kaydedildiğinde tablo oluşur.',
                action: data.period == null
                    ? null
                    : TextButton(
                        onPressed: () => select(allTime),
                        child: const Text('Tüm zamanları göster'),
                      ),
              );
            }
            if (rows.isEmpty) {
              final filtered =
                  search.text.isNotEmpty ||
                  (duo ? mine : minimumThree && data.completed >= 3);
              return EmptyView(
                filtered
                    ? 'Eşleşme bulunamadı'
                    : duo
                    ? 'Henüz ikili oluşmadı'
                    : kind == TableKind.voting
                    ? 'Henüz açıklanmış puan yok'
                    : 'Bu dönemde kayıt yok',
                art: filtered ? EmptyArt.search : EmptyArt.votes,
                action: filtered
                    ? TextButton(
                        onPressed: () => setState(() {
                          search.clear();
                          searchOpen = false;
                          mine = false;
                          minimumThree = false;
                        }),
                        child: const Text('Filtreleri temizle'),
                      )
                    : null,
              );
            }
            return _RankedRow(
              index,
              rows[index - 1],
              kind,
              sort,
              data.period ?? allTime,
              seasonId: data.period,
              leader: valueFor(rows.first, sort, assists: assists),
            );
          },
        );
      },
    );
  }
}

String _headline(Json row, String sort, {required bool assists}) {
  final value = valueFor(row, sort, assists: assists);
  if (value < 0) return '—';
  if (sort == 'avg_rating') return ratingFixed(value);
  final percent = sort == 'win_rate' || sort == 'attendance_rate' ? '%' : '';
  return '$percent${rating(value)}';
}

Future<void> _openPlayer(
  BuildContext context,
  Json row, {
  required String period,
}) async {
  FocusScope.of(context).unfocus();
  await push<void>(
    context,
    PlayerPage(
      row['member_id'] as String,
      initialName: row.name,
      period: period,
    ),
  );
}

/// The top three as a podium: avatars first, numbers second.
class _Podium extends StatelessWidget {
  const _Podium(this.rows, this.sort, this.period);
  final List<Json> rows;
  final String sort, period;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final assists = context.club.enabled('assists');
    final me = context.club.memberId;
    // Display order: 2nd, 1st, 3rd, so the leader stands in the middle.
    const order = [1, 0, 2];
    const heights = [68.0, 92.0, 58.0];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (slot, rank) in order.indexed)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: slot == 0 ? 0 : 8),
                child: Semantics(
                  button: true,
                  label:
                      '${rank + 1}. sıra ${rows[rank].name}, ${_headline(rows[rank], sort, assists: assists)}',
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () =>
                        _openPlayer(context, rows[rank], period: period),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PersonAvatar(
                          rows[rank].name,
                          url: rows[rank]['avatar_url'],
                          size: rank == 0 ? 64 : 52,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          rows[rank].name.split(' ').first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: rows[rank]['member_id'] == me
                                ? c.accent
                                : c.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          height: heights[slot],
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: rank == 0 ? c.tint(c.accent) : c.field,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(10),
                            ),
                            border: rank == 0
                                ? Border(
                                    top: BorderSide(
                                      color: c.accent.withValues(alpha: .6),
                                      width: 2,
                                    ),
                                  )
                                : null,
                          ),
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            children: [
                              Text(
                                '${rank + 1}',
                                style: board(
                                  rank == 0 ? 30 : 24,
                                  color: rank == 0 ? c.accent : c.secondary,
                                ),
                              ),
                              if (rank == 0)
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _headline(
                                      rows[rank],
                                      sort,
                                      assists: assists,
                                    ),
                                    style: board(22),
                                  ),
                                )
                              else
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _headline(
                                      rows[rank],
                                      sort,
                                      assists: assists,
                                    ),
                                    style: board(18, color: c.secondary),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RankedRow extends StatelessWidget {
  const _RankedRow(
    this.index,
    this.row,
    this.kind,
    this.sort,
    this.period, {
    required this.seasonId,
    required this.leader,
  });
  final Json row;
  final TableKind kind;
  final int index;
  final String sort, period;
  final String? seasonId;
  final num leader;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final me = context.club.memberId;
    final assists = context.club.enabled('assists');
    final pair = kind == TableKind.pair;
    final self = pair ? row.hasPlayer(me) : row['member_id'] == me;
    final headline = _headline(row, sort, assists: assists);
    final summary = switch (kind) {
      TableKind.results =>
        "${row['matches_played']} maç · ${row.record} · %${rating(row['win_rate'])}",
      TableKind.pair =>
        "${row['matches_together']} maç · ${row.record} · %${rating(row['win_rate'])}",
      TableKind.scoring => [
        "${row['matches_played']} maç",
        "${row['goals']} gol",
        if (assists) "${row['assists']} asist",
      ].join(' · '),
      TableKind.voting => "${row['mvps']} kez maçın oyuncusu",
      TableKind.reliability =>
        "${row['matches_played']} maç · ${row['late_cancels']} geç iptal · ${row['no_shows']} gelmedi",
    };
    final scores = (row['rating_form'] as List?)?.cast<num>() ?? [];
    final value = valueFor(row, sort, assists: assists);
    final Widget? visual = switch (kind) {
      TableKind.results || TableKind.pair => RecordBar(
        wins: (row['wins'] as num?)?.toInt() ?? 0,
        draws: (row['draws'] as num?)?.toInt() ?? 0,
        losses: (row['losses'] as num?)?.toInt() ?? 0,
      ),
      TableKind.scoring => ValueMeter(
        value.toDouble().clamp(0, double.infinity),
        max: leader <= 0 ? 1 : leader.toDouble(),
      ),
      TableKind.reliability => ValueMeter(
        ((row['attendance_rate'] as num?) ?? 0).toDouble(),
        max: 100,
        color: ((row['attendance_rate'] as num?) ?? 0) < 60
            ? c.warning
            : c.accent,
      ),
      TableKind.voting => null,
    };
    return Column(
      children: [
        const Divider(height: 1),
        InkWell(
          onTap: () async {
            FocusScope.of(context).unfocus();
            if (pair) {
              await push<void>(
                context,
                H2HPage(
                  initialMemberA: row['member_a_id'] as String,
                  initialMemberB: row['member_b_id'] as String,
                  initialSeasonId: seasonId,
                ),
              );
              return;
            }
            await _openPlayer(context, row, period: period);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$index',
                      style: board(19, color: index <= 3 ? c.ink : c.muted),
                    ),
                  ),
                ),
                if (!pair) ...[
                  PersonAvatar(row.name, url: row['avatar_url'], size: 40),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pair
                            ? "${row['member_a_name']} + ${row['member_b_name']}"
                            : row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          color: self ? c.accent : c.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(summary, style: detailText(context)),
                      if (visual != null) ...[
                        const SizedBox(height: 7),
                        visual,
                      ],
                      if (kind == TableKind.results &&
                          row['recent_form'].isNotEmpty) ...[
                        const SizedBox(height: 7),
                        ResultMarks(row['recent_form']),
                      ],
                    ],
                  ),
                ),
                if (kind == TableKind.voting && scores.length > 1) ...[
                  const SizedBox(width: 8),
                  RatingSparkline(scores, width: 64, height: 28),
                ],
                const SizedBox(width: 8),
                FlexibleValue(headline),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class FlexibleValue extends StatelessWidget {
  const FlexibleValue(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 84),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, style: board(27)),
    ),
  );
}
