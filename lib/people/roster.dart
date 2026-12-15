import 'package:abonman/core.dart';

import 'data.dart';
import 'player.dart';
import 'shared.dart';

class RosterPage extends StatefulWidget {
  const RosterPage({super.key});
  @override
  State<RosterPage> createState() => _RosterPageState();
}

class _RosterPageState extends State<RosterPage> {
  final search = TextEditingController();
  String position = '';
  String sort = 'overall';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final club = context.club, c = context.c;
    final showScores = club.enabled('attribute_cards');
    return GroupData<List<Json>>(
      load: fetchCards,
      builder: (players, refresh) {
        final guests = players.where((p) => p['is_guest'] == true).length;
        final fields = switch (showScores ? sort : 'name') {
          'overall' => ['overall', 'vote_count'],
          'votes' => ['vote_count', 'overall'],
          _ => <String>[],
        };
        final rows =
            players
                .where(
                  (p) =>
                      (position == '' ||
                          p.positionsPlayed.contains(position)) &&
                      matchesSearch(p, search.text),
                )
                .toList()
              ..sort((a, b) => comparePlayers(a, b, fields));
        return ListView.builder(
          padding: pagePadding,
          physics: listPhysics,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHead(
                    'Kadro',
                    subtitle: [
                      '${players.length - guests} üye',
                      if (guests > 0) '$guests misafir',
                    ].join(' · '),
                    trailing: showScores
                        ? SortMenu(
                            const {
                              'overall': 'Genel puan',
                              'votes': 'Oy sayısı',
                              'name': 'İsim (A–Z)',
                            },
                            sort,
                            (s) => setState(() => sort = s),
                          )
                        : null,
                  ),
                  gap,
                  PlayerSearch(search, () => setState(() {})),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in {'': 'Tümü', ...positions}.entries)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: QuickFilter(
                              entry.value,
                              entry.key == position,
                              () => setState(() => position = entry.key),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (rows.isNotEmpty)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${rows.length} oyuncu',
                            style: detailText(context),
                          ),
                        ),
                        if (showScores)
                          Text('Genel puan / 5', style: detailText(context)),
                      ],
                    ),
                  const SizedBox(height: 8),
                ],
              );
            }
            if (rows.isEmpty) {
              if (players.isEmpty) {
                return EmptyView(
                  'Henüz oyuncu yok',
                  detail: 'Davetle gruba katılan oyuncular burada görünür.',
                );
              }
              return EmptyView(
                'Eşleşen oyuncu yok',
                icon: LucideIcons.search,
                action: TextButton(
                  onPressed: () => setState(() {
                    position = '';
                    search.clear();
                  }),
                  child: const Text('Filtreleri temizle'),
                ),
              );
            }
            final row = rows[index - 1];
            final self = row['member_id'] == club.memberId;
            return Column(
              children: [
                const Divider(height: 1),
                InkWell(
                  onTap: () async {
                    FocusScope.of(context).unfocus();
                    var changed = false;
                    await push<void>(
                      context,
                      PlayerPage(
                        row['member_id'],
                        onUpdate: () => changed = true,
                      ),
                    );
                    if (changed && mounted) await refresh();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        PersonAvatar(
                          row.name,
                          url: row['avatar_url'],
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.name + (self ? ' · Sen' : ''),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: self ? c.accent : c.ink,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(row.identity, style: detailText(context)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (showScores)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(rating(row['overall']), style: board(27)),
                              Text(
                                "${row['vote_count']} oy",
                                style: detailText(context),
                              ),
                            ],
                          )
                        else
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: c.muted,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
