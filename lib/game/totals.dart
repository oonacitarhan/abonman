part of 'game.dart';

typedef _PlayerSide = ({String id, String side});
typedef _Tally = ({int goals, int assists});
typedef _TotalsResult = ({bool saved, bool syncScore, int scoreA, int scoreB});

const _zero = (goals: 0, assists: 0);

String _contributions(_Tally? tally, {required bool assists}) {
  if (tally == null) return '';
  return [
    if (tally.goals > 0) '${tally.goals} gol',
    if (assists && tally.assists > 0) '${tally.assists} asist',
  ].join(' · ');
}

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

  int _sideGoals(String side) => totals.entries
      .where((e) => e.key.side == side)
      .fold<int>(0, (n, e) => n + e.value.goals);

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

  Future<void> save({bool syncScore = false}) async {
    final pending = changes;
    setState(() => saving = true);
    try {
      if (pending.isNotEmpty) {
        await db.rpc(
          'rpc_save_match_totals',
          params: {
            'p_group_id': widget.match['group_id'],
            'p_match_id': widget.match['id'],
            'p_changes': pending,
          },
        );
      }
      if (mounted) {
        Navigator.pop<_TotalsResult>(context, (
          saved: pending.isNotEmpty,
          syncScore: syncScore,
          scoreA: _sideGoals('A').clamp(0, 99),
          scoreB: _sideGoals('B').clamp(0, 99),
        ));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> exit(bool popped, _TotalsResult? result) async {
    if (popped || saving) return;
    if (await confirm(
          context,
          'Kaydetmeden çıkılsın mı?',
          'Yaptığın değişiklikler kaybolacak.',
          label: 'Çık',
          danger: true,
        ) &&
        mounted) {
      Navigator.pop<_TotalsResult>(context, (
        saved: false,
        syncScore: false,
        scoreA: 0,
        scoreB: 0,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final changed = changes.isNotEmpty;
    final goalA = _sideGoals('A');
    final goalB = _sideGoals('B');
    final scoreDiffers =
        widget.match['score_a'] != goalA || widget.match['score_b'] != goalB;
    final showSync =
        (goalA > 0 || goalB > 0) &&
        (changed || scoreDiffers || widget.match['status'] != 'completed');

    final unassigned = widget.roster
        .where((r) => r['status'] == 'main' && r['team'] == null)
        .toList();
    final otherSide = unassignedSide == 'A' ? 'B' : 'A';
    final unassignedOther = [
      for (final r in unassigned)
        if ((totals[(id: r['member_id'] as String, side: otherSide)] ??
                _zero) !=
            _zero)
          r,
    ];
    final orphanedBySide = <String, List<_PlayerSide>>{
      for (final side in _sides)
        side: [
          for (final key in original.keys)
            if (key.side == side &&
                (roster[key.id]?['status'] != 'main' ||
                    (roster[key.id]?['team'] != null &&
                        roster[key.id]?['team'] != key.side)))
              key,
        ],
    };

    final compact =
        MediaQuery.sizeOf(context).width < 354 ||
        MediaQuery.textScalerOf(context).scale(16) > 18;
    return PopScope<_TotalsResult>(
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
              _constrainWidth(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      for (final side in _sides) ...[
                        if (side == 'B') const SizedBox(width: 24),
                        Expanded(child: _TeamName(side, widget.match)),
                        Text(
                          '${side == 'A' ? goalA : goalB}',
                          style: board(28),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              if (!compact)
                _constrainWidth(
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
                ),
              Expanded(
                child: AbsorbPointer(
                  absorbing: saving,
                  child: _constrainWidth(
                    ListView(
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
                            'Takımı belli olmayan oyuncular için hangi takım adına kaydedeceğini seç.',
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
                            player(
                              (
                                id: r['member_id'] as String,
                                side: unassignedSide,
                              ),
                              compact,
                              otherSideNote: _otherSideSummary(
                                r['member_id'] as String,
                                otherSide,
                              ),
                            ),
                          if (unassignedOther.isNotEmpty) ...[
                            _gap,
                            heading(
                              Row(
                                children: [
                                  _TeamName(otherSide, widget.match),
                                  const SizedBox(width: 8),
                                  Text(
                                    '· diğer takım kayıtları',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: c.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final r in unassignedOther)
                              player((
                                id: r['member_id'] as String,
                                side: otherSide,
                              ), compact),
                          ],
                          _section,
                        ],
                        for (final side in _sides)
                          if (orphanedBySide[side]!.isNotEmpty) ...[
                            heading(
                              Row(
                                children: [
                                  _TeamName(side, widget.match),
                                  const SizedBox(width: 8),
                                  Text(
                                    '· kadro dışı kayıtlar',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: c.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final key in orphanedBySide[side]!)
                              player(key, compact, removeOnly: true),
                            _section,
                          ],
                        Text(
                          'Gol kayıtları tek başına resmi skoru değiştirmez. Aşağıdan kaydedip skoru tek adımda eşitleyebilirsin.',
                          style: TextStyle(color: c.secondary, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border(top: BorderSide(color: c.line)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: _constrainWidth(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ActionButton(
                        'Kaydet',
                        icon: LucideIcons.check,
                        loading: saving,
                        onPressed: changed && !saving
                            ? () => save(syncScore: false)
                            : null,
                      ),
                      if (showSync) ...[
                        const SizedBox(height: 8),
                        ActionButton(
                          'Kaydet ve skoru eşitle ($goalA - $goalB)',
                          secondary: true,
                          icon: LucideIcons.checkCheck,
                          onPressed: !saving
                              ? () => save(syncScore: true)
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _otherSideSummary(String memberId, String otherSide) {
    final t = totals[(id: memberId, side: otherSide)];
    if (t == null || (t.goals == 0 && t.assists == 0)) return null;
    final parts = [
      if (t.goals > 0) '${t.goals} gol',
      if (widget.assists && t.assists > 0) '${t.assists} asist',
    ];
    if (parts.isEmpty) return null;
    return '${_team(widget.match, otherSide)}: ${parts.join(', ')}';
  }

  Widget heading(Widget label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Align(alignment: Alignment.centerLeft, child: label),
  );

  Widget player(
    _PlayerSide key,
    bool compact, {
    bool removeOnly = false,
    String? otherSideNote,
  }) {
    final c = context.c;
    final t = totals[key] ?? _zero;
    final row = roster[key.id];
    final name = row == null ? 'Oyuncu' : _name(row);
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (otherSideNote != null)
          Text(
            otherSideNote,
            style: TextStyle(fontSize: 12.5, color: c.warning),
          ),
      ],
    );
    Widget counter(bool goal) {
      final label = goal ? 'Gol' : 'Asist';
      final value = goal ? t.goals : t.assists;
      final old = original[key] ?? _zero;
      final maximum = removeOnly ? (goal ? old.goals : old.assists) : 99;
      void change(int delta) {
        unawaited(HapticFeedback.selectionClick());
        setState(() {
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
      }

      return SizedBox(
        width: 122,
        child: Column(
          children: [
            if (compact)
              Text(label, style: TextStyle(color: c.secondary, fontSize: 13)),
            Row(
              children: [
                IconButton(
                  tooltip: '$name · $label azalt',
                  onPressed: value > 0 ? () => change(-1) : null,
                  color: c.ink,
                  icon: const Icon(LucideIcons.minus, size: 18),
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$value',
                      style: board(23, color: value == 0 ? c.muted : c.ink),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '$name · $label artır',
                  onPressed: value < maximum ? () => change(1) : null,
                  color: value > 0 ? c.accent : c.ink,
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
