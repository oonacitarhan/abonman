part of 'game.dart';

typedef _PlayerSide = ({String id, String side});
typedef _Tally = ({int goals, int assists});
const _zero = (goals: 0, assists: 0);

Map<_PlayerSide, _Tally> _tallies(List<Json> events) {
  final totals = <_PlayerSide, _Tally>{};
  for (final event in events) {
    for (final goal in [true, false]) {
      final id =
          event[goal ? 'scorer_member_id' : 'assist_member_id'] as String?;
      if (id == null) continue;
      final key = (id: id, side: event['team'] as String);
      final t = totals[key] ?? _zero;
      totals[key] = (
        goals: t.goals + (goal ? 1 : 0),
        assists: t.assists + (goal ? 0 : 1),
      );
    }
  }
  return totals;
}

class _TotalsEditor extends StatefulWidget {
  const _TotalsEditor(this.match, this.roster, this.events, this.assists);
  final Json match;
  final List<Json> roster, events;
  final bool assists;

  @override
  State<_TotalsEditor> createState() => _TotalsEditorState();
}

class _TotalsEditorState extends State<_TotalsEditor> {
  late final original = _tallies(widget.events);
  late final totals = {...original};
  late final roster = {for (final r in widget.roster) r['member_id']: r};
  String unassignedSide = 'A';
  bool saving = false;

  List<Json> get changes => [
    for (final e in totals.entries)
      if ((original[e.key] ?? _zero) != e.value)
        {
          'member_id': e.key.id,
          'team': e.key.side,
          'old_goals': original[e.key]?.goals ?? 0,
          'old_assists': original[e.key]?.assists ?? 0,
          'goals': e.value.goals,
          'assists': e.value.assists,
        },
  ];

  Future<void> save() async {
    setState(() => saving = true);
    try {
      await db.rpc(
        'rpc_save_match_totals',
        params: {
          'p_group_id': widget.match['group_id'],
          'p_match_id': widget.match['id'],
          'p_changes': changes,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> exit(bool popped, bool? result) async {
    if (popped || saving) return;
    if (await confirm(
          context,
          'Kaydetmeden çıkılsın mı?',
          'Yaptığın değişiklikler kaybolacak.',
          label: 'Çık',
          danger: true,
        ) &&
        mounted) {
      Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final changed = changes.isNotEmpty;
    final unassigned = widget.roster.where(
      (r) => r['status'] == 'main' && r['team'] == null,
    );
    final compact =
        MediaQuery.sizeOf(context).width < 354 ||
        MediaQuery.textScalerOf(context).scale(16) > 18;
    return PopScope<bool>(
      canPop: !changed && !saving,
      onPopInvokedWithResult: exit,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Geri',
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Text(widget.assists ? 'Goller ve asistler' : 'Goller'),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    for (final side in _sides) ...[
                      if (side == 'B') const SizedBox(width: 24),
                      Expanded(child: _TeamName(side, widget.match)),
                      Text(
                        '${totals.entries.where((e) => e.key.side == side).fold<int>(0, (n, e) => n + e.value.goals)}',
                        style: board(28),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1),
              if (!compact)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Expanded(child: Text('Oyuncu')),
                      const SizedBox(
                        width: 122,
                        child: Center(child: Text('Gol')),
                      ),
                      if (widget.assists)
                        const SizedBox(
                          width: 122,
                          child: Center(child: Text('Asist')),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: AbsorbPointer(
                  absorbing: saving,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      for (final side in _sides)
                        if (roster.values.any(
                          (r) => r['status'] == 'main' && r['team'] == side,
                        )) ...[
                          heading(_TeamName(side, widget.match)),
                          for (final r in widget.roster)
                            if (r['status'] == 'main' && r['team'] == side)
                              player((
                                id: r['member_id'] as String,
                                side: side,
                              ), compact),
                          _section,
                        ],
                      if (unassigned.isNotEmpty) ...[
                        const Text(
                          'Takımı belli olmayan oyuncular için önce takım seç.',
                        ),
                        _gap,
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: [
                            for (final side in _sides)
                              ButtonSegment(
                                value: side,
                                label: _TeamName(side, widget.match),
                              ),
                          ],
                          selected: {unassignedSide},
                          onSelectionChanged: (s) =>
                              setState(() => unassignedSide = s.first),
                        ),
                        _gap,

                        for (final r in unassigned)
                          player((
                            id: r['member_id'] as String,
                            side: unassignedSide,
                          ), compact),
                        _section,
                      ],
                      for (final key in original.keys)
                        if (roster[key.id]?['status'] != 'main' ||
                            (roster[key.id]?['team'] != null &&
                                roster[key.id]?['team'] != key.side)) ...[
                          heading(_TeamName(key.side, widget.match)),
                          player(key, compact, removeOnly: true),
                        ],
                      Text(
                        'Gol kayıtları maç skorunu değiştirmez. Skor ekranında gollere eşitleyebilirsin.',
                        style: TextStyle(color: context.c.secondary),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: ActionButton(
                  'Kaydet',
                  icon: LucideIcons.check,
                  onPressed: changed && !saving ? save : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget heading(Widget label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Align(alignment: Alignment.centerLeft, child: label),
  );

  Widget player(_PlayerSide key, bool compact, {bool removeOnly = false}) {
    final t = totals[key] ?? _zero;
    final row = roster[key.id];
    final name = row == null ? 'Oyuncu' : _name(row);
    final title = Text(
      name,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    Widget counter(bool goal) {
      final label = goal ? 'Gol' : 'Asist';
      final value = goal ? t.goals : t.assists;
      final old = original[key] ?? _zero;
      final maximum = removeOnly ? (goal ? old.goals : old.assists) : 99;
      void change(int delta) => setState(() {
        final live = totals[key] ?? _zero;
        final n = ((goal ? live.goals : live.assists) + delta).clamp(
          0,
          maximum,
        );
        totals[key] = (
          goals: goal ? n : live.goals,
          assists: goal ? live.assists : n,
        );
      });
      return SizedBox(
        width: 122,
        child: Column(
          children: [
            if (compact)
              Text(
                label,
                style: TextStyle(color: context.c.secondary, fontSize: 13),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: '$name · $label azalt',
                  onPressed: value > 0 ? () => change(-1) : null,
                  icon: const Icon(LucideIcons.minus, size: 18),
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$value',
                      style: board(
                        23,
                        color: value == 0 ? context.c.muted : context.c.ink,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '$name · $label artır',
                  onPressed: value < maximum ? () => change(1) : null,
                  color: context.c.accent,
                  icon: const Icon(LucideIcons.plus, size: 20),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final controls = [counter(true), if (widget.assists) counter(false)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 10 : 6),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: 6),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: controls,
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: title),
                    ...controls,
                  ],
                ),
        ),
      ],
    );
  }
}
