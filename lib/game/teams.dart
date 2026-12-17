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
  Json? _activeDraft;
  final List<DrawConstraint> _constraints = [];
  String _preset = 'Otomatik';

  bool _usesForm(TeamsTab tab) =>
      context.clubRead.enabled('voting') &&
      !const ['completed', 'cancelled'].contains(tab.match['status']);

  Future<void> _loadDraft() async {
    if (!context.clubRead.enabled('minigames') ||
        const ['completed', 'cancelled'].contains(widget.match['status'])) {
      if (_activeDraft != null && mounted) {
        setState(() => _activeDraft = null);
      }
      return;
    }
    try {
      final row = await db
          .from('match_drafts')
          .select('*')
          .eq('match_id', widget.match['id'])
          .eq('status', 'active')
          .maybeSingle();
      if (!mounted) return;
      setState(() => _activeDraft = row);
    } catch (_) {
      // Table/mock may be unavailable in isolated unit tests.
    }
  }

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
    unawaited(_loadDraft());
  }

  void _reset() {
    _match = {...widget.match};
    _dirty = false;
    _selected = null;
    _index = -1;
    final savedFormation = (_match['team_a_formation'] as String?)?.trim();
    _preset = savedFormation != null && savedFormation.isNotEmpty
        ? savedFormation
        : 'Otomatik';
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
    if (newMatch ||
        widget.match['updated_at'] != oldWidget.match['updated_at'] ||
        widget.match['status'] != oldWidget.match['status'] ||
        changed) {
      unawaited(_loadDraft());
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

  Future<void> _draw(List<Footballer> players, {int step = 1}) async {
    final before = _signature(widget);
    final options =
        _draws ??
        await compute<DrawRequest, List<Split>>(drawsWithConstraints, (
          players: players,
          constraints: List<DrawConstraint>.of(_constraints),
        ));
    if (!mounted || before != _signature(widget) || options.isEmpty) return;
    _draws = options;
    final nextIndex = _index < 0
        ? 0
        : (_index + step + options.length) % options.length;
    _index = nextIndex;
    final split = options[_index];
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _slots = {
        ...formation(split.a, 'A', preset: _preset),
        ...formation(split.b, 'B', preset: _preset),
      };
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
      final a = _slots[prev], b = _slots[id];
      if (a == null && b == null) return;
      _slots.remove(prev);
      _slots.remove(id);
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

  void _arrange(List<Footballer> players, {String? preset}) {
    final activePreset = preset ?? _preset;
    _slots = {
      for (final side in _sides)
        ...formation(
          players.where((p) => _slots[p.id]?.team == side).toList(),
          side,
          preset: activePreset,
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

  Future<void> _startDraft(List<Footballer> players) async {
    if (players.length < 2) return;
    final draft = await sheet<Json>(
      context,
      _CaptainDraftSetupSheet(match: _match, players: players),
    );
    if (draft != null && mounted) {
      setState(() {
        _activeDraft = draft['status'] == 'active' ? draft : null;
        _dirty = false;
      });
      widget.refresh();
    }
  }

  Future<void> _editTactics() async {
    final saved = await sheet<Json>(context, _TacticsEditorSheet(_match));
    if (saved != null && mounted) {
      setState(() {
        _match = {
          ..._match,
          'team_a_note': saved['team_a_note'],
          'team_b_note': saved['team_b_note'],
          'team_a_formation': saved['team_a_formation'],
          'team_b_formation': saved['team_b_formation'],
        };
        final f = (saved['team_a_formation'] as String?)?.trim();
        if (f != null && f.isNotEmpty) _preset = f;
      });
      toast(context, 'Taktik notları kaydedildi.');
      widget.refresh();
    }
  }

  Future<void> _editConstraints(List<Footballer> players) async {
    final updated = await sheet<List<DrawConstraint>>(
      context,
      _DrawConstraintsSheet(
        players: players,
        initial: List<DrawConstraint>.of(_constraints),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _constraints
          ..clear()
          ..addAll(updated);
        _draws = null;
        _index = -1;
      });
    }
  }

  Future<void> _ratePlayer(Footballer player) async {
    try {
      final cards = await fetchCards(_match['group_id'], member: player.member);
      if (!mounted) return;
      final card =
          cards.firstOrNull ??
          <String, dynamic>{
            'member_id': player.member,
            'display_name': player.name,
            'primary_position': player.position,
          };
      final saved = await sheet<bool>(context, RatingsEditor(card));
      if (saved == true && mounted) {
        setState(() {
          _cards = _getCards();
          _draws = null;
        });
        toast(context, '${player.name} puanları kaydedildi.');
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _openUnratedPicker(List<Footballer> unrated) async {
    if (unrated.isEmpty) return;
    if (unrated.length == 1) {
      await _ratePlayer(unrated.first);
      return;
    }
    final picked = await sheet<Footballer>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Puanı olmayan oyuncular'),
          const SizedBox(height: 4),
          Text(
            'Başlangıç puanı girmek için bir oyuncu seç.',
            style: TextStyle(color: context.c.secondary, fontSize: 14),
          ),
          _gap,
          for (final p in unrated)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(
                width: 28,
                child: Center(
                  child: p.number != null
                      ? Text('${p.number}', style: board(20))
                      : const Icon(LucideIcons.shirt, size: 18),
                ),
              ),
              title: Text(
                p.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(p.position),
              trailing: const Icon(LucideIcons.chevronRight, size: 18),
              onTap: () => Navigator.pop(context, p),
            ),
        ],
      ),
    );
    if (picked != null && mounted) {
      await _ratePlayer(picked);
    }
  }

  Future<void> _onPop(bool popped, Object? result) async {
    if (popped || _saving) return;
    if (await confirm(
          context,
          'Kaydedilmemiş değişiklikler var',
          'Yaptığın takım düzenlemeleri henüz yayınlanmadı. Çıkarsan kaybolacak.',
          label: 'Çık',
          danger: true,
        ) &&
        mounted) {
      setState(() => _dirty = false);
      Navigator.of(context).pop();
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
    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: _onPop,
      child: FutureBuilder<Map<String, Json>>(
        future: _cards,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadError(
              () => setState(() {
                _cards = _getCards();
              }),
            );
          }
          if (!snapshot.hasData) {
            return const LoadingView(kind: LoadingKind.pitch);
          }
          return _content([
            for (final row in rows)
              Footballer.fromCard(
                row,
                snapshot.data![row['member_id']] ?? {},
                _name(row),
              ),
          ]);
        },
      ),
    );
  }

  Widget _content(List<Footballer> players) {
    final c = context.c;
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
    final summaryA = teamSummary(sides['A']!);
    final summaryB = teamSummary(sides['B']!);
    final valid =
        waiting.isEmpty &&
        sides.values.every(
          (team) =>
              team.isNotEmpty && team.length <= _match['players_per_side'],
        );
    final selected = players.where((p) => p.id == _selected).firstOrNull;
    final hasTeams = _slots.isNotEmpty;
    final field = players.where((p) => !p.keeper).toList();
    final unrated = field.where((p) => p.overall <= 0).toList();
    final rated = field.length - unrated.length;
    if (!hasTeams && !edit) {
      return const EmptyView(
        'Takımlar henüz belli değil',
        detail:
            'Yönetici takımları yayınladığında dizilişi burada görebilirsin.',
        icon: LucideIcons.shirt,
      );
    }

    final minigames = context.club.enabled('minigames');
    if (minigames &&
        _activeDraft != null &&
        _activeDraft!['status'] == 'active') {
      return SingleChildScrollView(
        padding: _pad,
        child: _constrainWidth(
          _LiveDraftBoard(
            match: _match,
            draft: _activeDraft!,
            players: players,
            onDraftChanged: (next) => setState(() => _activeDraft = next),
            onCompleted: () {
              setState(() {
                _activeDraft = null;
                _dirty = false;
              });
              widget.refresh();
            },
            onCancelled: () {
              setState(() => _activeDraft = null);
              widget.refresh();
            },
          ),
        ),
      );
    }

    final playersPerSide = (_match['players_per_side'] as num?)?.toInt() ?? 7;
    final presets = formationPresets(playersPerSide);
    final venue = _venueName(_match);
    final date = _matchDateLabel(_match);
    final footerParts = [
      'Abonman',
      ?venue,
      '${playersPerSide}v$playersPerSide',
      if (valid && rated > 0) 'Denge %${balance.fairness}',
    ];
    final shareLines = [
      _match['title'],
      [if (date.isNotEmpty) date, ?venue].join(' · '),
      for (final side in _sides)
        "${_team(_match, side)} · ${sides[side]!.map((p) => p.name).join(', ')}",
    ].where((line) => line.toString().trim().isNotEmpty).join('\n');

    final noteA = (_match['team_a_note'] as String?)?.trim();
    final noteB = (_match['team_b_note'] as String?)?.trim();
    final formA = (_match['team_a_formation'] as String?)?.trim();
    final formB = (_match['team_b_formation'] as String?)?.trim();
    final hasTacticsNote =
        (noteA != null && noteA.isNotEmpty) ||
        (noteB != null && noteB.isNotEmpty) ||
        (formA != null && formA.isNotEmpty) ||
        (formB != null && formB.isNotEmpty);

    return SingleChildScrollView(
      padding: _pad,
      child: _constrainWidth(
        AbsorbPointer(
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
                      tooltip: 'Kura kısıtları',
                      onPressed: players.length < 2
                          ? null
                          : () => _editConstraints(players),
                      icon: Badge(
                        isLabelVisible: _constraints.isNotEmpty,
                        label: Text('${_constraints.length}'),
                        child: const Icon(LucideIcons.link2),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Takım adları ve renkler',
                      onPressed: _edit,
                      icon: const Icon(LucideIcons.shirt),
                    ),
                    IconButton(
                      tooltip: 'Taktik notları',
                      onPressed: _editTactics,
                      icon: const Icon(LucideIcons.clipboardList),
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
                if (minigames && !hasTeams && players.length >= 2) ...[
                  const SizedBox(height: 8),
                  ActionButton(
                    'Kaptan draftı',
                    icon: LucideIcons.swords,
                    secondary: true,
                    onPressed: () => _startDraft(players),
                  ),
                ],
                if (_constraints.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _editConstraints(players),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: c.tint(c.accent),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: c.accent.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(LucideIcons.link2, size: 15, color: c.accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${_constraints.length} kura kısıtı aktif · düzenlemek için dokun',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (_draws != null && _draws!.length > 1 && _index >= 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.line),
                    ),
                    child: Row(
                      children: [
                        TextButton.icon(
                          onPressed: () => _draw(players, step: -1),
                          icon: const Icon(LucideIcons.chevronLeft, size: 16),
                          label: const Text('Önceki'),
                        ),
                        Expanded(
                          child: Text(
                            'Seçenek ${_index + 1} / ${_draws!.length}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: c.secondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _draw(players, step: 1),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Sonraki'),
                              SizedBox(width: 4),
                              Icon(LucideIcons.chevronRight, size: 16),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                _gap,
                if (!hasTeams)
                  Text(
                    _usesForm(widget)
                        ? 'Kura, mevkileri ve takım ortalamalarını dengeler. Genel puanın ağırlığı %${100 - formPercent}, son 3 maçın ortalamasının ağırlığı %$formPercent. Form yoksa genel puan kullanılır.'
                        : 'Kura, oyuncu puanlarını ve mevkileri dengeler. İstersen aşağıdan tek tek de seçebilirsin.',
                    style: TextStyle(color: c.secondary),
                  ),
              ],
              if (hasTeams) ...[
                _MatchCard(
                  _match,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    child: Column(
                      children: [
                        if (edit && selected != null)
                          Container(
                            padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                            decoration: BoxDecoration(
                              color: c.tint(c.accent),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: c.accent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.arrowLeftRight,
                                  size: 15,
                                  color: c.accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${selected.name} seçildi · takas için dokun',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: c.ink,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(48, 32),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    foregroundColor: c.ink,
                                  ),
                                  onPressed: () =>
                                      setState(() => _selected = null),
                                  child: const Text('İptal'),
                                ),
                              ],
                            ),
                          )
                        else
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
                                      color: c.secondary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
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
                        if (hasTacticsNote) ...[
                          const SizedBox(height: 10),
                          _TacticsNotesStrip(
                            match: _match,
                            noteA: noteA,
                            noteB: noteB,
                            formA: formA,
                            formB: formB,
                          ),
                        ],
                      ],
                    ),
                  ),
                  _capture,
                  footer: footerParts.join(' · '),
                ),
                if (edit && presets.length > 1) ...[
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Text(
                          'Diziliş:',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.secondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        for (final preset in presets) ...[
                          ChoiceChip(
                            label: Text(preset),
                            selected: _preset == preset,
                            onSelected: (_) {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() {
                                _preset = preset;
                                _arrange(players, preset: preset);
                              });
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ],
                if (edit && minigames && players.length >= 2) ...[
                  const SizedBox(height: 8),
                  ActionButton(
                    'Kaptan draftı',
                    icon: LucideIcons.swords,
                    secondary: true,
                    onPressed: () => _startDraft(players),
                  ),
                ],
                if (sides['A']!.isNotEmpty &&
                    sides['B']!.isNotEmpty &&
                    rated > 0) ...[
                  _gap,
                  _TeamComparisonStrip(
                    match: _match,
                    summaryA: summaryA,
                    summaryB: summaryB,
                    showForm: _usesForm(widget),
                  ),
                ],
                _gap,
                if (edit) ...[
                  if (unrated.isNotEmpty) ...[
                    Panel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(LucideIcons.info, size: 18, color: c.warning),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${field.length} saha oyuncusundan $rated tanesinin puanı var. Puanı olmayanlar sıfır sayılır.',
                              style: TextStyle(
                                fontSize: 13,
                                color: c.secondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 38),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            onPressed: () => _openUnratedPicker(unrated),
                            child: const Text('Puanla'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_dirty || !valid) ...[
                    _gap,
                    ActionButton(
                      'Takımları yayınla',
                      onPressed: valid ? () => _save(players) : null,
                    ),
                    if (!valid)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Her oyuncuyu bir takıma yerleştir. Takım başına en fazla ${_match['players_per_side']} oyuncu seçebilirsin.',
                          style: TextStyle(color: c.warning),
                        ),
                      ),
                  ],
                  if (selected == null) ...[
                    _gap,
                    Text(
                      'Takas için iki oyuncuya dokun. Konumunu değiştirmek için basılı tutup sürükle.',
                      style: TextStyle(color: c.secondary, fontSize: 14),
                    ),
                  ],
                  _gap,
                ],
                if (valid && selected == null)
                  _ShareCard(
                    _capture,
                    shareLines,
                    _match['id'],
                    filename: 'abonman-kadro.png',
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
                        style: TextStyle(
                          color: c.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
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
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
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
                            leading: SizedBox(
                              width: 28,
                              child: Center(
                                child: p.number != null
                                    ? Text('${p.number}', style: board(24))
                                    : const Icon(LucideIcons.shirt, size: 20),
                              ),
                            ),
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
      ),
    );
  }
}

class _TeamComparisonStrip extends StatelessWidget {
  const _TeamComparisonStrip({
    required this.match,
    required this.summaryA,
    required this.summaryB,
    required this.showForm,
  });
  final Json match;
  final TeamSummary summaryA;
  final TeamSummary summaryB;
  final bool showForm;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final colorA = _color(match['team_a_color'] as String?);
    final colorB = _color(match['team_b_color'] as String?);
    final ringA = needsKitRing(colorA, c.dark);
    final ringB = needsKitRing(colorB, c.dark);
    final skillNames = skills.values.toList();

    Widget dot(Color color, bool ring) => Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(
          color: ring ? (c.dark ? c.secondary : c.strong) : c.strong,
          width: ring ? 1.3 : 0.8,
        ),
      ),
    );

    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              dot(colorA, ringA),
              const SizedBox(width: 6),
              Expanded(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Ort. ${_number(summaryA.avgOverall)} vs ${_number(summaryB.avgOverall)}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (showForm)
                      Text(
                        'Form ${_number(summaryA.avgForm)} vs ${_number(summaryB.avgForm)}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              dot(colorB, ringB),
            ],
          ),
          if (summaryA.fieldCount > 0 && summaryB.fieldCount > 0) ...[
            const SizedBox(height: 8),
            Divider(height: 1, color: c.line),
            const SizedBox(height: 8),
            Row(
              children: [
                for (int i = 0; i < skillNames.length; i++)
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          skillNames[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: c.muted),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_number(summaryA.skillAverages[i])}·${_number(summaryB.skillAverages[i])}',
                          style: board(14, color: c.secondary),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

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
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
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
          const SizedBox(height: 6),
          Wrap(
            children: [
              for (final entry in kitColors.entries)
                Builder(
                  builder: (context) {
                    final swatch = parseKitColor(entry.key);
                    final selected =
                        (draft['team_${side}_color'] as String?)
                            ?.toUpperCase() ==
                        entry.key.toUpperCase();
                    final ring = needsKitRing(swatch, c.dark);
                    return IconButton(
                      tooltip: entry.value,
                      onPressed: () => setState(() {
                        draft['team_${side}_color'] = entry.key;
                        if (kitColors.values.contains(names[side]!.text)) {
                          names[side]!.text = entry.value;
                        }
                      }),
                      icon: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: swatch,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? c.accent
                                : ring
                                ? (c.dark ? c.secondary : c.strong)
                                : c.strong,
                            width: selected ? 2.5 : (ring ? 1.5 : 1),
                          ),
                        ),
                        child: selected
                            ? Icon(
                                LucideIcons.check,
                                size: 17,
                                color: kitInk(swatch),
                              )
                            : null,
                      ),
                    );
                  },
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
            if ((draft['team_a_color'] as String?)?.toUpperCase() ==
                (draft['team_b_color'] as String?)?.toUpperCase()) {
              throw const FormatException('Takımlar için farklı renkler seç.');
            }
            Navigator.pop(context, draft);
          },
        ),
      ],
    );
  }
}

class _TacticsNotesStrip extends StatelessWidget {
  const _TacticsNotesStrip({
    required this.match,
    this.noteA,
    this.noteB,
    this.formA,
    this.formB,
  });

  final Json match;
  final String? noteA, noteB, formA, formB;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget row(String side, String? form, String? note) {
      final hasForm = form != null && form.isNotEmpty;
      final hasNote = note != null && note.isNotEmpty;
      if (!hasForm && !hasNote) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TeamName(side, match),
            if (hasForm) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: c.field,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.line),
                ),
                child: Text(form, style: board(12, color: c.secondary)),
              ),
            ],
            if (hasNote) ...[
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  note,
                  style: TextStyle(fontSize: 12.5, color: c.secondary),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [row('A', formA, noteA), row('B', formB, noteB)],
      ),
    );
  }
}

class _TacticsEditorSheet extends StatefulWidget {
  const _TacticsEditorSheet(this.match);
  final Json match;

  @override
  State<_TacticsEditorSheet> createState() => _TacticsEditorSheetState();
}

class _TacticsEditorSheetState extends State<_TacticsEditorSheet> {
  late final _noteA = TextEditingController(
    text: widget.match['team_a_note'] as String? ?? '',
  );
  late final _noteB = TextEditingController(
    text: widget.match['team_b_note'] as String? ?? '',
  );
  late String _formA =
      (widget.match['team_a_formation'] as String?)?.trim().isNotEmpty == true
      ? widget.match['team_a_formation'] as String
      : 'Otomatik';
  late String _formB =
      (widget.match['team_b_formation'] as String?)?.trim().isNotEmpty == true
      ? widget.match['team_b_formation'] as String
      : 'Otomatik';
  bool _saving = false;

  @override
  void dispose() {
    _noteA.dispose();
    _noteB.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final Json result = await db.rpc(
        'rpc_save_match_tactics',
        params: {
          'p_match_id': widget.match['id'],
          'p_team_a_note': _noteA.text.trim(),
          'p_team_b_note': _noteB.text.trim(),
          'p_team_a_formation': _formA == 'Otomatik' ? null : _formA,
          'p_team_b_formation': _formB == 'Otomatik' ? null : _formB,
        },
      );
      if (mounted) Navigator.pop(context, result);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perSide = (widget.match['players_per_side'] as num?)?.toInt() ?? 7;
    final presets = formationPresets(perSide);
    Widget section(
      String side,
      TextEditingController ctrl,
      String form,
      ValueChanged<String> onForm,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TeamName(side, widget.match),
        const SizedBox(height: 8),
        if (presets.length > 1) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in presets)
                ChoiceChip(
                  label: Text(p),
                  selected: form == p,
                  onSelected: _saving ? null : (_) => onForm(p),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: ctrl,
          maxLength: 140,
          maxLines: 2,
          decoration: InputDecoration(
            labelText: '${_team(widget.match, side)} taktik notu',
            hintText: 'Örn. Ön alan baskısı, hızlı kanat geçişleri',
          ),
        ),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Taktik notları ve diziliş'),
        const SizedBox(height: 4),
        Text(
          'Notlar sahanın altında görünür ve paylaşılan kadro görseline eklenir.',
          style: TextStyle(fontSize: 13.5, color: context.c.secondary),
        ),
        _gap,
        section('A', _noteA, _formA, (v) => setState(() => _formA = v)),
        _gap,
        section('B', _noteB, _formB, (v) => setState(() => _formB = v)),
        _gap,
        ActionButton(
          'Taktikleri kaydet',
          icon: LucideIcons.check,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

class _DrawConstraintsSheet extends StatefulWidget {
  const _DrawConstraintsSheet({required this.players, required this.initial});

  final List<Footballer> players;
  final List<DrawConstraint> initial;

  @override
  State<_DrawConstraintsSheet> createState() => _DrawConstraintsSheetState();
}

class _DrawConstraintsSheetState extends State<_DrawConstraintsSheet> {
  late final List<DrawConstraint> _items = List<DrawConstraint>.of(
    widget.initial,
  );
  late String _first = widget.players.first.member;
  late String _second = widget.players.length > 1
      ? widget.players[1].member
      : widget.players.first.member;
  bool _together = true;

  void _add() {
    if (_first == _second) {
      toast(context, 'İki farklı oyuncu seç.');
      return;
    }
    setState(() {
      _items.removeWhere(
        (c) =>
            (c.first == _first && c.second == _second) ||
            (c.first == _second && c.second == _first),
      );
      _items.add((first: _first, second: _second, together: _together));
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final names = {for (final p in widget.players) p.member: p.name};
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Kura kısıtları'),
        const SizedBox(height: 4),
        Text(
          'Birlikte oynamasını veya farklı takımlara düşmesini istediğin çiftleri belirle. Kura bu kurallara göre çekilir.',
          style: TextStyle(fontSize: 13.5, color: c.secondary),
        ),
        _gap,
        DropdownButtonFormField<String>(
          initialValue: _first,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '1. Oyuncu'),
          items: [
            for (final p in widget.players)
              DropdownMenuItem(
                value: p.member,
                child: Text(p.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _first = v);
          },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _second,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '2. Oyuncu'),
          items: [
            for (final p in widget.players)
              DropdownMenuItem(
                value: p.member,
                child: Text(p.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _second = v);
          },
        ),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: true,
              icon: Icon(LucideIcons.link2, size: 15),
              label: Text('Aynı takımda tut'),
            ),
            ButtonSegment(
              value: false,
              icon: Icon(LucideIcons.unlink2, size: 15),
              label: Text('Ayrı takımlara koy'),
            ),
          ],
          selected: {_together},
          onSelectionChanged: (s) => setState(() => _together = s.first),
        ),
        const SizedBox(height: 10),
        ActionButton(
          'Kısıt ekle',
          icon: LucideIcons.plus,
          secondary: true,
          onPressed: () async => _add(),
        ),
        if (_items.isNotEmpty) ...[
          _gap,
          for (final (i, item) in _items.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                item.together ? LucideIcons.link2 : LucideIcons.unlink2,
                size: 18,
                color: item.together ? c.success : c.warning,
              ),
              title: Text(
                '${names[item.first] ?? 'Oyuncu'} & ${names[item.second] ?? 'Oyuncu'}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                item.together ? 'Aynı takımda' : 'Ayrı takımlarda',
                style: TextStyle(color: c.secondary),
              ),
              trailing: IconButton(
                tooltip: 'Kısıtı kaldır',
                icon: const Icon(LucideIcons.trash2, size: 18),
                onPressed: () => setState(() => _items.removeAt(i)),
              ),
            ),
        ],
        _gap,
        ActionButton(
          'Uygula',
          icon: LucideIcons.check,
          onPressed: () async => Navigator.pop(context, _items),
        ),
      ],
    );
  }
}
