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
  String sort = 'avg_rating';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _showColumnHelp(BuildContext context, {required bool showAverage}) {
    final c = context.c;
    sheet<void>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Kadro göstergeleri'),
          const SizedBox(height: 14),
          const Text(
            'Son 3 maç',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'En yeni maç sağda görünür. G galibiyet, B beraberlik, M mağlubiyet.',
            style: TextStyle(color: c.secondary),
          ),
          const SizedBox(height: 10),
          const ResultMarks(['G', 'B', 'M']),
          if (showAverage) ...[
            const Divider(height: 28),
            const Text(
              'Ort. / 10',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              'Son üç maçta açıklanan oyuncu puanlarının 10 üzerinden ortalaması. Kaleciler puanlanmaz.',
              style: TextStyle(color: c.secondary),
            ),
          ],
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Anladım'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final club = context.club, c = context.c;
    final showAverage = club.enabled('voting');
    final selected = !showAverage && sort == 'avg_rating' ? 'wins' : sort;
    return GroupData<List<Json>>(
      load: fetchRosterForm,
      loadingKind: LoadingKind.roster,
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
                  ChipStripFade(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 20),
                      child: Row(
                        children: [
                          for (final entry in {
                            '': 'Tümü',
                            ...positions,
                          }.entries)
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
                        Semantics(
                          button: true,
                          label: 'Kadro sütun açıklamaları',
                          child: InkWell(
                            onTap: () => _showColumnHelp(
                              context,
                              showAverage: showAverage,
                            ),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 4,
                                horizontal: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    LucideIcons.info,
                                    size: 14,
                                    color: c.muted,
                                  ),
                                  const SizedBox(width: 6),
                                  _FormColumns(showAverage: showAverage),
                                ],
                              ),
                            ),
                          ),
                        ),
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
                  art: EmptyArt.squad,
                  detail: 'Davetle gruba katılan oyuncular burada görünür.',
                );
              }
              return EmptyView(
                'Eşleşen oyuncu yok',
                art: EmptyArt.search,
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
            final badge = row.rolePill;
            final form = row['recent_form'] as List? ?? const [];
            final winStreak = (row['current_win_streak'] as num?)?.toInt() ?? 0;
            final attendanceStreak =
                (row['current_attendance_streak'] as num?)?.toInt() ?? 0;
            final hotWin =
                winStreak >= 3 ||
                (form.length >= 3 && form.every((r) => r == 'G'));
            final hotAttendance = attendanceStreak >= 5;
            final textScale = (MediaQuery.textScalerOf(context).scale(13) / 13)
                .clamp(1.0, double.infinity);
            final compact =
                MediaQuery.sizeOf(context).width < 340 || textScale > 1.2;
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
                        initialName: row.name,
                        onUpdate: () => changed = true,
                      ),
                    );
                    if (changed && mounted) await refresh();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        KitAvatar(
                          row.name,
                          url: row['avatar_url'],
                          size: 48,
                          keeper: row.goalkeeper,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      row.name + (self ? ' · Sen' : ''),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: self ? c.accent : c.ink,
                                      ),
                                    ),
                                  ),
                                  if (!compact && hotWin) ...[
                                    const SizedBox(width: 5),
                                    Tooltip(
                                      message: winStreak >= 3
                                          ? '$winStreak maç galibiyet serisi'
                                          : 'Son 3 maç galibiyet',
                                      child: Icon(
                                        LucideIcons.flame,
                                        size: 14,
                                        color: c.success,
                                      ),
                                    ),
                                  ] else if (!compact && hotAttendance) ...[
                                    const SizedBox(width: 5),
                                    Tooltip(
                                      message:
                                          '$attendanceStreak maç katılım serisi',
                                      child: Icon(
                                        LucideIcons.calendarCheck,
                                        size: 14,
                                        color: c.accent,
                                      ),
                                    ),
                                  ],
                                  if (!compact && badge != null) ...[
                                    const SizedBox(width: 6),
                                    _RolePill(
                                      badge,
                                      accent:
                                          row['role'] == 'owner' ||
                                          row['role'] == 'admin',
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (row['shirt_number'] != null)
                                    NumberPlate('#${row['shirt_number']}'),
                                  PositionTag(row.positionsPlayed.first),
                                  if (row.positionsPlayed.length > 1)
                                    Text(
                                      row.positionsPlayed.skip(1).join(' · '),
                                      style: detailText(context),
                                    ),
                                  if (compact && badge != null)
                                    Text(badge, style: detailText(context)),
                                ],
                              ),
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

class _RolePill extends StatelessWidget {
  const _RolePill(this.label, {required this.accent});
  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: accent ? c.tint(c.accent) : c.field,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: accent ? c.accent.withValues(alpha: 0.3) : c.line,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: accent ? c.accent : c.secondary,
        ),
      ),
    );
  }
}

class _FormColumns extends StatelessWidget {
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
        ? Text('Son 3 maç', style: detail)
        : form.isEmpty
        ? Text('Maç yok', style: detail)
        : ResultMarks(form, cellWidth: 22 * scale);
    final score = header
        ? Text('Ort. / 10', style: detail)
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                ratingFixed(average),
                maxLines: 1,
                semanticsLabel: average == null
                    ? 'Puan yok'
                    : 'Ortalama ${ratingFixed(average)} / 10',
                style: board(
                  23,
                  color: average == null ? context.c.muted : context.c.ink,
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                width: 44,
                child: ValueMeter(
                  average?.toDouble() ?? 0,
                  max: 10,
                  height: 4,
                  color: average == null ? context.c.muted : context.c.accent,
                ),
              ),
            ],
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
          width: 60 * scale,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(fit: BoxFit.scaleDown, child: score),
          ),
        ),
      ],
    );
  }
}
