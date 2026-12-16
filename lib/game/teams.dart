part of 'game.dart';

class TeamsTab extends StatefulWidget {
  const TeamsTab({
    super.key,
    required this.match,
    required this.roster,
    required this.refresh,
  });
  final Json match;
  final List<Json> roster;
  final VoidCallback refresh;
  @override
  State<TeamsTab> createState() => _TeamsTabState();
}

class _TeamsTabState extends State<TeamsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _capture = GlobalKey();
  late Future<Map<String, Json>> _cards = _getCards();
  late Json _match;
  Map<String, Slot> _slots = {};
  String? _selected;
  bool _dirty = false, _saving = false;
  List<Split>? _draws;
  int _index = -1;

  bool _usesForm(TeamsTab tab) =>
      context.club.enabled('voting') &&
      !const ['completed', 'cancelled'].contains(tab.match['status']);

  Future<Map<String, Json>> _getCards() async {
    final ids = [
      for (final r in widget.roster)
        if (r['status'] == 'main') r['member_id'] as String,
    ];
    if (ids.isEmpty ||
        ids.length == 1 &&
            !widget.roster.any(
              (r) => r['status'] == 'main' && r['team'] != null,
            )) {
      return {};
    }
    final String groupId = widget.match['group_id'];
    final (cards, form) = await (
      db
          .rpc('rpc_get_field_cards', params: {'p_group_id': groupId})
          .inFilter('member_id', ids),
      _usesForm(widget)
          ? fetchRosterForm(groupId, members: ids)
          : Future.value(<Json>[]),
    ).wait;
    final scores = {
      for (final row in form) row['member_id']: row['avg_rating'],
    };
    return {
      for (final Json card in cards)
        card['member_id']: {...card, 'avg_rating': scores[card['member_id']]},
    };
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    _match = {...widget.match};
    _dirty = false;
    _selected = null;
    _index = -1;
    _slots = {
      for (final r in widget.roster)
        if (r['status'] == 'main' && r['team'] != null)
          r['id']: (
            team: r['team'] as String,
            x: (r['pitch_x'] as num?)?.toDouble() ?? -1.0,
            y: (r['pitch_y'] as num?)?.toDouble() ?? -1.0,
          ),
    };
  }

  String _signature(TeamsTab tab) =>
      (tab.roster
              .where((r) => r['status'] == 'main')
              .map((r) => "${r['id']}|${r['member_id']}|${r['slot_type']}")
              .toList()
            ..sort())
          .join(',');
  @override
  void didUpdateWidget(TeamsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newMatch = widget.match['id'] != oldWidget.match['id'];
    final changed =
        newMatch ||
        _usesForm(oldWidget) != _usesForm(widget) ||
        _signature(oldWidget) != _signature(widget);
    if (changed) {
      _cards = _getCards();
      _draws = null;
    }
    if (!_dirty ||
        newMatch ||
        const ['completed', 'cancelled'].contains(widget.match['status'])) {
      _reset();
    } else if (changed) {
      final ids = widget.roster
          .where((r) => r['status'] == 'main')
          .map((r) => r['id'])
          .toSet();
      _slots.removeWhere((id, _) => !ids.contains(id));
      _index = -1;
      _selected = null;
    }
  }

  Future<void> _draw(List<Footballer> players) async {
    final before = _signature(widget);
    final options =
        _draws ?? await compute<List<Footballer>, List<Split>>(draws, players);
    if (!mounted || before != _signature(widget) || options.isEmpty) return;
    _draws = options;
    _index = (_index + 1) % options.length;
    final split = options[_index];
    setState(() {
      _slots = {...formation(split.a, 'A'), ...formation(split.b, 'B')};
      _selected = null;
      _dirty = true;
    });
  }

  Future<void> _save(List<Footballer> players) async {
    setState(() => _saving = true);
    try {
      await db.rpc(
        'rpc_save_match_teams',
        params: {
          'p_match_id': _match['id'],
          'p_group_id': _match['group_id'],
          'p_publish': true,
          for (final field in [
            'team_a_name',
            'team_b_name',
            'team_a_color',
            'team_b_color',
          ])
            'p_$field': _match[field],
          'p_assignments': [
            for (final p in players)
              {
                'registrationId': p.id,
                'memberId': p.member,
                'team': _slots[p.id]?.team,
                'pitchX': _slots[p.id]?.x,
                'pitchY': _slots[p.id]?.y,
              },
          ],
        },
      );
      if (!mounted) return;
      _dirty = false;
      _selected = null;
      toast(context, 'Takımlar yayınlandı.');
      widget.refresh();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _select(String id) {
    setState(() {
      final prev = _selected;
      if (prev == null) {
        _selected = id;
        return;
      }
      _selected = null;
      if (prev == id) return;
      final a = _slots.remove(prev), b = _slots.remove(id);
      if (a != null) _slots[id] = a;
      if (b != null) _slots[prev] = b;
      _dirty = true;
    });
  }

  void _move(String id, String side, List<Footballer> players) {
    setState(() {
      _slots[id] = (team: side, x: 0.0, y: 0.0);
      _arrange(players);
    });
  }

  void _arrange(List<Footballer> players) {
    _slots = {
      for (final side in _sides)
        ...formation(
          players.where((p) => _slots[p.id]?.team == side).toList(),
          side,
        ),
    };
    _selected = null;
    _dirty = true;
  }

  Future<void> _edit() async {
    final result = await sheet<Json>(context, _KitEditor(_match));
    if (result != null && mounted) {
      setState(() {
        _match = result;
        _dirty = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rows = widget.roster.where((r) => r['status'] == 'main').toList();
    if (rows.length < 2 && _slots.isEmpty) {
      return const EmptyView(
        'Kadro henüz hazır değil',
        detail: 'Takımları kurmak için en az iki oyuncu gerekiyor.',
        icon: LucideIcons.users,
      );
    }
    return FutureBuilder<Map<String, Json>>(
      future: _cards,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LoadError(
            () => setState(() {
              _cards = _getCards();
            }),
          );
        }
        if (!snapshot.hasData) return const LoadingView();
        return _content([
          for (final row in rows)
            Footballer.fromCard(
              row,
              snapshot.data![row['member_id']] ?? {},
              _name(row),
            ),
        ]);
      },
    );
  }

  Widget _content(List<Footballer> players) {
    final edit =
        context.club.isAdmin &&
        !const ['completed', 'cancelled'].contains(widget.match['status']);
    final sides = {
      for (final side in _sides)
        side: players.where((p) => _slots[p.id]?.team == side).toList(),
    };
    for (final side in _sides) {
      if (sides[side]!.any((p) => _slots[p.id]!.x < 0 || _slots[p.id]!.y < 0)) {
        _slots.addAll(formation(sides[side]!, side));
      }
    }
    final waiting = players.where((p) => !_slots.containsKey(p.id)).toList();
    final balance = evaluate(sides['A']!, sides['B']!);
    final valid =
        waiting.isEmpty &&
        sides.values.every(
          (team) =>
              team.isNotEmpty && team.length <= _match['players_per_side'],
        );
    final selected = players.where((p) => p.id == _selected).firstOrNull;
    final hasTeams = _slots.isNotEmpty;
    final field = players.where((p) => !p.keeper);
    final rated = field.where((p) => p.overall > 0).length;
    if (!hasTeams && !edit) {
      return const EmptyView(
        'Takımlar henüz belli değil',
        detail:
            'Yönetici takımları yayınladığında dizilişi burada görebilirsin.',
        icon: LucideIcons.shirt,
      );
    }
    return SingleChildScrollView(
      padding: _pad,
      child: AbsorbPointer(
        absorbing: _saving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (edit) ...[
              Row(
                children: [
                  Expanded(
                    child: ActionButton(
                      hasTeams ? 'Yeniden çek' : 'Dengeli takımlar kur',
                      icon: LucideIcons.shuffle,
                      secondary: hasTeams,
                      onPressed: players.length < 2
                          ? null
                          : () => _draw(players),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Takım adları ve renkler',
                    onPressed: _edit,
                    icon: const Icon(LucideIcons.shirt),
                  ),
                  if (hasTeams)
                    IconButton(
                      tooltip: 'Mevkilere göre diz',
                      onPressed: () => setState(() => _arrange(players)),
                      icon: const Icon(LucideIcons.layoutGrid),
                    ),
                  if (_dirty)
                    IconButton(
                      tooltip: 'Değişiklikleri geri al',
                      onPressed: () => setState(_reset),
                      icon: const Icon(LucideIcons.undo2),
                    ),
                ],
              ),
              _gap,
              if (!hasTeams)
                Text(
                  _usesForm(widget)
                      ? 'Kura, mevkileri ve takım ortalamalarını dengeler. Genel puanın ağırlığı %${100 - formPercent}, son 3 maçın ortalamasının ağırlığı %$formPercent. Form yoksa genel puan kullanılır.'
                      : 'Kura, oyuncu puanlarını ve mevkileri dengeler. İstersen aşağıdan tek tek de seçebilirsin.',
                  style: TextStyle(color: context.c.secondary),
                ),
            ],
            if (hasTeams) ...[
              _MatchCard(
                _match,
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _TeamName('A', _match),
                            ),
                          ),
                          if (valid && rated > 0)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Text(
                                'Denge %${balance.fairness}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: context.c.secondary,
                                ),
                              ),
                            ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _TeamName('B', _match),
                            ),
                          ),
                        ],
                      ),
                      _gap,
                      _Pitch(
                        _match,
                        players,
                        _slots,
                        _selected,
                        edit ? _select : null,
                        (id, slot) => setState(() {
                          _slots[id] = slot;
                          _selected = null;
                          _dirty = true;
                        }),
                      ),
                    ],
                  ),
                ),
                _capture,
              ),
              _gap,
              if (edit) ...[
                if (rated < field.length)
                  Text(
                    '${field.length} saha oyuncusundan $rated tanesinin puanı var. Puanı olmayan saha oyuncuları sıfır kabul edilir.',
                    style: TextStyle(fontSize: 13, color: context.c.secondary),
                  ),
                if (_dirty || !valid) ...[
                  _gap,
                  ActionButton(
                    'Takımları yayınla',
                    onPressed: valid ? () => _save(players) : null,
                  ),
                  if (!valid)
                    Text(
                      'Her oyuncuyu bir takıma yerleştir. Takım başına en fazla ${_match['players_per_side']} oyuncu seçebilirsin.',
                      style: TextStyle(color: context.c.warning),
                    ),
                ],
                _gap,
                Text(
                  selected == null
                      ? 'Takas için iki oyuncuya dokun. Konumunu değiştirmek için basılı tutup sürükle.'
                      : '${selected.name} seçildi. Takas için ikinci oyuncuya dokun.',
                  style: TextStyle(color: context.c.secondary),
                ),
                _gap,
              ],
              if (valid && selected == null)
                _ShareCard(
                  _capture,
                  [
                    _match['title'],
                    for (final side in _sides)
                      "${_team(_match, side)} · ${sides[side]!.map((p) => p.name).join(', ')}",
                  ].join('\n'),
                  _match['id'],
                ),
            ],
            for (final side in [if (waiting.isNotEmpty) '', ..._sides]) ...[
              _section,
              if (side.isEmpty)
                const SectionTitle('Takım bekleyenler')
              else
                Row(
                  children: [
                    Expanded(child: _TeamName(side, _match)),
                    Text(
                      '${sides[side]!.length} / ${_match['players_per_side']}',
                      style: TextStyle(color: context.c.secondary),
                    ),
                  ],
                ),
              _gap,
              if (side.isEmpty || sides[side]!.isNotEmpty)
                Panel(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (final p in side.isEmpty ? waiting : sides[side]!)
                        ListTile(
                          onTap: edit ? () => _select(p.id) : null,
                          selected: p.id == _selected,
                          title: Text(
                            p.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            [
                              p.position,
                              if (p.overall > 0)
                                'Genel ${_number(p.overall, 2)}',
                              if (p.recentAverage != null)
                                'Form ${_number(p.recentAverage!, 2)}',
                            ].join(' · '),
                          ),
                          leading: p.number != null
                              ? Text('${p.number}', style: board(24))
                              : const Icon(LucideIcons.shirt),
                          trailing: edit
                              ? PopupMenuButton<String>(
                                  tooltip: 'Takıma taşı',
                                  onSelected: (value) =>
                                      _move(p.id, value, players),
                                  itemBuilder: (_) => [
                                    for (final target in _sides)
                                      if (side != target)
                                        PopupMenuItem(
                                          value: target,
                                          enabled:
                                              sides[target]!.length <
                                              _match['players_per_side'],
                                          child: _TeamName(target, _match),
                                        ),
                                  ],
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

const _bibs = {
  'Beyaz': '#F2F6F3',
  'Siyah': '#1C2420',
  'Yeşil': '#1E8E4E',
  'Turuncu': '#EA580C',
  'Kırmızı': '#DC2626',
  'Mavi': '#2563EB',
  'Sarı': '#EAB308',
};

class _KitEditor extends StatefulWidget {
  const _KitEditor(this.match);
  final Json match;
  @override
  State<_KitEditor> createState() => _KitEditorState();
}

class _KitEditorState extends State<_KitEditor> {
  late final Json draft = {...widget.match};
  late final names = {
    for (final side in ['a', 'b'])
      side: TextEditingController(text: draft['team_${side}_name']),
  };
  @override
  void dispose() {
    for (final name in names.values) {
      name.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('Takım adları ve renkler'),
      for (final side in names.keys) ...[
        _gap,
        TextField(
          controller: names[side],
          maxLength: 40,
          decoration: InputDecoration(
            labelText: side == 'a' ? 'Birinci takım' : 'İkinci takım',
            counterText: '',
          ),
        ),
        Wrap(
          children: [
            for (final entry in _bibs.entries)
              IconButton(
                tooltip: entry.key,
                onPressed: () => setState(() {
                  draft['team_${side}_color'] = entry.value;
                  if (_bibs.containsKey(names[side]!.text)) {
                    names[side]!.text = entry.key;
                  }
                }),
                icon: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: _color(entry.value),
                    shape: BoxShape.circle,
                    border: Border.all(color: context.c.strong),
                  ),
                  child: draft['team_${side}_color'] == entry.value
                      ? Icon(
                          LucideIcons.check,
                          size: 18,
                          color: _contrast(_color(entry.value)),
                        )
                      : null,
                ),
              ),
          ],
        ),
      ],
      _gap,
      ActionButton(
        'Uygula',
        onPressed: () async {
          for (final side in names.keys) {
            final name = names[side]!.text.trim();
            if (name.isEmpty) {
              throw const FormatException('İki takımın adını da gir.');
            }
            draft['team_${side}_name'] = name;
          }
          if (draft['team_a_color'] == draft['team_b_color']) {
            throw const FormatException('Takımlar için farklı renkler seç.');
          }
          Navigator.pop(context, draft);
        },
      ),
    ],
  );
}
