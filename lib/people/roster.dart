import 'package:abonman/core.dart';
import 'package:intl/intl.dart' show NumberFormat;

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
  String sort = 'avg_rating';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final club = context.club, c = context.c;
    final showAverage = club.enabled('voting');
    final selected = !showAverage && sort == 'avg_rating' ? 'wins' : sort;
    return GroupData<List<Json>>(
      load: fetchRosterForm,
      builder: (players, refresh) {
        final guests = players.where((p) => p['is_guest'] == true).length;
        final fields = switch (selected) {
          'avg_rating' => ['avg_rating', 'wins'],
          'wins' => ['wins', if (showAverage) 'avg_rating'],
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
                    trailing: SortMenu(
                      {
                        if (showAverage) 'avg_rating': 'Ortalama',
                        'wins': 'Galibiyet',
                        'name': 'İsim (A–Z)',
                      },
                      selected,
                      (s) => setState(() => sort = s),
                    ),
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
                        _FormColumns(showAverage: showAverage),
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
                        _FormColumns(player: row, showAverage: showAverage),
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

class _FormColumns extends StatelessWidget {
  static final _averageFormat = NumberFormat('0.00', 'tr_TR');
  const _FormColumns({required this.showAverage, this.player});
  final bool showAverage;
  final Json? player;

  @override
  Widget build(BuildContext context) {
    final header = player == null;
    final form = player?['recent_form'] as List? ?? const [];
    final average = player?.goalkeeper == true
        ? null
        : player?['avg_rating'] as num?;
    final detail = detailText(context);
    final scale = (MediaQuery.textScalerOf(context).scale(13) / 13).clamp(
      1.0,
      double.infinity,
    );
    final stacked = MediaQuery.sizeOf(context).width < 340 || scale > 1.2;
    final results = header
        ? Tooltip(
            message:
                'En yeni maç sağda. G galibiyet, B beraberlik, M mağlubiyet.',
            child: Text('Son 3 maç', style: detail),
          )
        : form.isEmpty
        ? Text('Maç yok', style: detail)
        : ResultMarks(form, cellWidth: 22 * scale);
    final score = header
        ? Tooltip(
            message: 'Son üç maçın açıklanan puanlarının ortalaması',
            child: Text('Ort. / 5', style: detail),
          )
        : Text(
            average == null ? '—' : _averageFormat.format(average),
            maxLines: 1,
            semanticsLabel: average == null
                ? 'Puan yok'
                : 'Ortalama ${rating(average)}',
            style: board(
              23,
              color: average == null ? context.c.muted : context.c.ink,
            ),
          );
    if (stacked || !showAverage) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [results, if (showAverage) score],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 80 * scale,
          child: Align(alignment: Alignment.centerRight, child: results),
        ),
        SizedBox(
          width: 56 * scale,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(fit: BoxFit.scaleDown, child: score),
          ),
        ),
      ],
    );
  }
}
