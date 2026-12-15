import 'package:abonman/core.dart';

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
  bool mine = false, minimumThree = false;
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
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
                  ),
                  const SizedBox(height: 18),
                  SeasonMenu(data, select),
                  if (data.completed > 0) ...[
                    gap,
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final tab in tabs)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: QuickFilter(
                                tab.label,
                                kind == tab,
                                () => setState(() {
                                  table = tab;
                                  metric = null;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                    gap,
                    PlayerSearch(
                      search,
                      () => setState(() {}),
                      hint: 'Oyuncu ara',
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      children: [
                        SortMenu(
                          options,
                          sort,
                          (key) => setState(() => metric = key),
                        ),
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
                            () => setState(() => minimumThree = !minimumThree),
                          ),
                      ],
                    ),
                    if (duo ||
                        kind == TableKind.results ||
                        kind == TableKind.reliability)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          duo
                              ? 'Aynı takımda en az iki maç oynayan ikililer'
                              : kind == TableKind.reliability
                              ? 'Geç iptaller ve gelinmeyen maçlar oranı düşürür.'
                              : 'G Galibiyet   ·   B Beraberlik   ·   M Mağlubiyet',
                          style: detailText(context),
                        ),
                      ),
                  ],
                ],
              );
            }
            if (data.completed == 0) {
              return EmptyView(
                'Bu dönemde tamamlanan maç yok',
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
                action: filtered
                    ? TextButton(
                        onPressed: () => setState(() {
                          search.clear();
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
            );
          },
        );
      },
    );
  }
}

class _RankedRow extends StatelessWidget {
  const _RankedRow(this.index, this.row, this.kind, this.sort, this.period);
  final Json row;
  final TableKind kind;
  final int index;
  final String sort, period;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final me = context.club.memberId;
    final assists = context.club.enabled('assists');
    final pair = kind == TableKind.pair;
    final self = pair ? row.hasPlayer(me) : row['member_id'] == me;
    final value = valueFor(row, sort, assists: assists);
    final headline = value < 0
        ? '—'
        : "${sort == 'win_rate' || sort == 'attendance_rate' ? '%' : ''}${rating(value)}";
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
      TableKind.voting =>
        "${rating(row['avg_rating'])} / 5 · ${row['mvps']} kez maçın oyuncusu",
      TableKind.reliability =>
        "${row['matches_played']} maç · ${row['late_cancels']} geç iptal · ${row['no_shows']} gelmedi",
    };
    final scores = (row['rating_form'] as List?)?.cast<num>() ?? [];
    return Column(
      children: [
        const Divider(height: 1),
        InkWell(
          onTap: () async {
            FocusScope.of(context).unfocus();
            final member = pair
                ? await sheet<String>(
                    context,
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SectionTitle('Oyuncu kartları'),
                        for (final side in ['a', 'b'])
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(row['member_${side}_name']),
                            trailing: const Icon(
                              LucideIcons.chevronRight,
                              size: 18,
                            ),
                            onTap: () => Navigator.pop(
                              context,
                              row['member_${side}_id'],
                            ),
                          ),
                      ],
                    ),
                  )
                : row['member_id'];
            if (member != null && context.mounted) {
              await push<void>(context, PlayerPage(member, period: period));
            }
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
                    child: Text('$index', style: board(19, color: c.muted)),
                  ),
                ),
                if (!pair) ...[
                  PersonAvatar(row.name, url: row['avatar_url'], size: 34),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pair
                            ? "${row['member_a_name']} + ${row['member_b_name']}"
                            : row.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          color: self ? c.accent : c.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(summary, style: detailText(context)),
                      if (kind == TableKind.results &&
                          row['recent_form'].isNotEmpty) ...[
                        const SizedBox(height: 6),
                        ResultMarks(row['recent_form']),
                      ],
                      if (kind == TableKind.voting && scores.isNotEmpty)
                        Text(
                          scores.map(rating).join('   '),
                          style: detailText(context),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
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
