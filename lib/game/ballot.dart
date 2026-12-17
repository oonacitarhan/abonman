part of 'game.dart';

bool _rateable(Json row, String voter) {
  final member = row['group_members'];
  final position =
      member?['profiles']?['primary_position'] ?? member?['guest_position'];
  return row['status'] == 'main' &&
      row['member_id'] != voter &&
      row['slot_type'] != 'gk' &&
      position != 'KL';
}

Future<bool> openMatchBallot(
  BuildContext context,
  Json match,
  String voter, {
  List<Json>? lineup,
  List<Json>? goals,
}) async {
  final players =
      lineup ??
      await db
          .from('match_registrations')
          .select(
            'member_id,status,slot_type,team,group_members(guest_name,guest_position,profiles(display_name,avatar_url,primary_position))',
          )
          .eq('group_id', match['group_id'])
          .eq('match_id', match['id'])
          .eq('status', 'main')
          .order('queue_order');
  final targets = players.where((p) => _rateable(p, voter)).toList();
  if (!context.mounted ||
      targets.isEmpty ||
      !players.any((p) => p['member_id'] == voter && p['status'] == 'main')) {
    return false;
  }
  final (saved, matchGoals) = await (
    db
        .from('match_ratings')
        .select('target_member_id,attributes,is_mvp_vote')
        .eq('group_id', match['group_id'])
        .eq('match_id', match['id'])
        .eq('voter_member_id', voter),
    goals != null
        ? Future<List<Json>>.value(goals)
        : db
              .from('match_goals')
              .select('team,scorer_member_id,assist_member_id')
              .eq('group_id', match['group_id'])
              .eq('match_id', match['id'])
              .then<List<Json>>(
                (rows) => rows,
                onError: (Object _) => <Json>[],
              ),
  ).wait;
  if (!context.mounted) return false;
  final changed = await push<bool>(
    context,
    _Ballot(match, targets, saved, matchGoals),
  );
  if (changed == true && context.mounted) {
    toast(context, 'Tercihin kaydedildi.');
  }
  return changed == true;
}

class _Ballot extends StatefulWidget {
  const _Ballot(this.match, this.players, this.saved, this.goals);
  final Json match;
  final List<Json> players, saved, goals;
  @override
  State<_Ballot> createState() => _BallotState();
}

class _BallotState extends State<_Ballot> {
  final _scores = <String, Map<String, int>>{};
  late final Map<String, _Tally> _stats = _memberStats(widget.goals);
  final _expanded = <String>{};
  String? _mvp;
  int _index = 0;
  int _direction = 1;
  bool _fastMode = false;
  bool _showMissing = false;
  bool _changed = false;
  bool _submitting = false;

  List<Json> get players => widget.players;
  bool _done(Json row) => _scores[row['member_id']]!.length == skills.length;
  bool _partial(Json row) {
    final len = _scores[row['member_id']]!.length;
    return len > 0 && len < skills.length;
  }

  static Map<String, _Tally> _memberStats(List<Json> events) {
    final map = <String, _Tally>{};
    for (final e in events) {
      final scorer = e['scorer_member_id'] as String?;
      if (scorer != null) {
        final cur = map[scorer] ?? _zero;
        map[scorer] = (goals: cur.goals + 1, assists: cur.assists);
      }
      final assister = e['assist_member_id'] as String?;
      if (assister != null) {
        final cur = map[assister] ?? _zero;
        map[assister] = (goals: cur.goals, assists: cur.assists + 1);
      }
    }
    return map;
  }

  @override
  void initState() {
    super.initState();
    for (final row in players) {
      final id = row['member_id'] as String;
      final saved = widget.saved
          .where((r) => r['target_member_id'] == id)
          .firstOrNull;
      final values = saved?['attributes'];
      _scores[id] = {
        for (final key in skills.keys)
          if (values?[key] is int && values[key] >= 1 && values[key] <= 10)
            key: values[key] as int,
      };
      if (saved?['is_mvp_vote'] == true) _mvp = id;
    }
    final first = players.indexWhere((row) => !_done(row));
    _index = first < 0 ? players.length : first;
  }

  double? _averageFor(String id) {
    final values = _scores[id]!;
    if (values.length != skills.length) return null;
    final total = values.values.reduce((a, b) => a + b);
    return total / skills.length;
  }

  int? _uniformValueFor(String id) {
    final values = _scores[id]!;
    if (values.length != skills.length) return null;
    final first = values.values.first;
    return values.values.every((v) => v == first) ? first : null;
  }

  void _quickFill(String id, int score) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() {
      final map = _scores[id]!;
      for (final key in skills.keys) {
        map[key] = score;
      }
      _showMissing = false;
      _changed = true;
    });
  }

  void _setSkill(String id, String key, int score) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() {
      _scores[id]![key] = score;
      if (_scores[id]!.length == skills.length) {
        _showMissing = false;
      }
      _changed = true;
    });
  }

  void _stepTo(int next) {
    setState(() {
      _direction = next >= _index ? 1 : -1;
      _index = next;
      _showMissing = false;
    });
  }

  void _advance() {
    final current = players[_index];
    if (!_done(current)) {
      unawaited(HapticFeedback.lightImpact());
      setState(() => _showMissing = true);
      return;
    }
    _stepTo(_index + 1);
  }

  void _skip() {
    final prevIndex = _index;
    final row = players[prevIndex];
    final id = row['member_id'] as String;
    final prevScores = Map<String, int>.from(_scores[id]!);
    final prevMvp = _mvp;
    final playerLabel = _name(row);
    setState(() {
      if (_mvp == id) _mvp = null;
      _scores[id]!.clear();
      _changed = true;
      _direction = 1;
      _index++;
      _showMissing = false;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$playerLabel atlandı.'),
          action: SnackBarAction(
            label: 'Geri al',
            textColor: context.c.accent,
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _scores[id]!
                  ..clear()
                  ..addAll(prevScores);
                _mvp = prevMvp;
                _direction = -1;
                _index = prevIndex;
                _showMissing = false;
              });
            },
          ),
        ),
      );
  }

  Future<void> _submit({bool skipAll = false}) async {
    final selected = skipAll ? <Json>[] : players.where(_done).toList();
    final partials = skipAll ? <Json>[] : players.where(_partial).toList();
    if (partials.isNotEmpty &&
        !await confirm(
          context,
          'Eksik puanlar var',
          '${partials.length} oyuncu için tüm özellikler seçilmedi. Eksik puanlar kaydedilmeden devam edilsin mi?',
          label: 'Eksikleri atlayıp gönder',
        )) {
      return;
    }
    if (!mounted) return;
    if (selected.isEmpty &&
        (widget.saved.isNotEmpty || players.any(_done)) &&
        !await confirm(
          context,
          'Puan vermeden bitirilsin mi?',
          'Bu maç için verdiğin tüm puanlar silinecek.',
          label: 'Puan vermeden bitir',
        )) {
      return;
    }
    if (!mounted || _submitting) return;
    setState(() => _submitting = true);
    try {
      await db.rpc(
        'rpc_submit_match_ratings',
        params: {
          'p_match_id': widget.match['id'],
          'p_ratings': [
            for (final row in selected)
              {
                'target_member_id': row['member_id'],
                'attributes': _scores[row['member_id']],
                'is_mvp_vote': row['member_id'] == _mvp,
              },
          ],
        },
      );
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _exit(bool popped, bool? result) async {
    if (popped || _submitting) return;
    if (await confirm(
          context,
          'Oylamadan çıkılsın mı?',
          'Göndermediğin puanlar kaybolacak.',
          label: 'Çık',
          danger: true,
        ) &&
        mounted) {
      Navigator.pop(context, false);
    }
  }

  Widget _statPills(String memberId) {
    final c = context.c;
    final t = _stats[memberId];
    if (t == null || (t.goals == 0 && t.assists == 0)) {
      return const SizedBox.shrink();
    }
    Widget pill(String text, {bool highlight = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight ? c.tint(c.accent) : c.field,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highlight ? c.accent.withValues(alpha: 0.35) : c.line,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: highlight ? c.accent : c.secondary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (t.goals > 0) pill('${t.goals} gol', highlight: true),
          if (t.assists > 0) pill('${t.assists} asist'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final review = _index == players.length;
    final count = players.where(_done).length;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return PopScope<bool>(
      canPop: !_changed && !_submitting,
      onPopInvokedWithResult: _exit,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Geri',
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Text(review ? 'Oylarını gözden geçir' : 'Oyuncuları puanla'),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              _constrainWidth(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$count / ${players.length} oyuncu puanlandı',
                              style: TextStyle(
                                color: c.secondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          if (!review)
                            TextButton(
                              onPressed: _submitting
                                  ? null
                                  : () => _stepTo(players.length),
                              child: const Text('Tümünü gör'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: count / players.length,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      if (!review) ...[
                        const SizedBox(height: 10),
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment<bool>(
                              value: false,
                              icon: Icon(
                                LucideIcons.slidersHorizontal,
                                size: 16,
                              ),
                              label: Text('Detaylı mod'),
                            ),
                            ButtonSegment<bool>(
                              value: true,
                              icon: Icon(LucideIcons.zap, size: 16),
                              label: Text('Hızlı mod'),
                            ),
                          ],
                          selected: {_fastMode},
                          onSelectionChanged: _submitting
                              ? null
                              : (selection) => setState(() {
                                  _fastMode = selection.first;
                                  _showMissing = false;
                                }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: review
                    ? SingleChildScrollView(
                        padding: _pad,
                        child: _constrainWidth(_review()),
                      )
                    : _fastMode
                    ? SingleChildScrollView(
                        padding: _pad,
                        child: _constrainWidth(_fastList()),
                      )
                    : AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        switchInCurve: const Cubic(0.23, 1, 0.32, 1),
                        switchOutCurve: const Cubic(0.23, 1, 0.32, 1),
                        transitionBuilder: (child, animation) {
                          if (reduceMotion) return child;
                          final slide = Tween<Offset>(
                            begin: Offset(_direction * 0.03, 0),
                            end: Offset.zero,
                          ).animate(animation);
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: slide,
                              child: child,
                            ),
                          );
                        },
                        child: SingleChildScrollView(
                          key: ValueKey(_index),
                          padding: _pad,
                          child: _constrainWidth(_rate(players[_index])),
                        ),
                      ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: _constrainWidth(
                review
                    ? ActionButton(
                        count == 0 ? 'Puan vermeden bitir' : 'Oylarımı gönder',
                        icon: LucideIcons.check,
                        loading: _submitting,
                        onPressed: _submitting ? null : _submit,
                      )
                    : _fastMode
                    ? Row(
                        children: [
                          if (!players.any(_done))
                            TextButton(
                              onPressed: _submitting
                                  ? null
                                  : () async {
                                      try {
                                        await _submit(skipAll: true);
                                      } catch (e) {
                                        if (context.mounted) {
                                          toast(context, errorText(e));
                                        }
                                      }
                                    },
                              child: const Text('Puan vermeden bitir'),
                            ),
                          Expanded(
                            child: ActionButton(
                              'Gözden geçir',
                              icon: LucideIcons.arrowRight,
                              onPressed: _submitting
                                  ? null
                                  : () async => _stepTo(players.length),
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          if (_index > 0)
                            IconButton(
                              tooltip: 'Önceki oyuncu',
                              icon: const Icon(LucideIcons.chevronLeft),
                              onPressed: _submitting
                                  ? null
                                  : () => _stepTo(_index - 1),
                            ),
                          TextButton(
                            onPressed: _submitting ? null : _skip,
                            child: const Text('Atla'),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: ActionButton(
                              _index == players.length - 1
                                  ? 'Gözden geçir'
                                  : 'Sonraki oyuncu',
                              secondary: !_done(players[_index]),
                              onPressed: _submitting
                                  ? null
                                  : () async => _advance(),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rate(Json row) {
    final c = context.c;
    final id = row['member_id'] as String;
    final values = _scores[id]!;
    final member = row['group_members'] as Json?;
    final profile = member?['profiles'];
    final avg = _averageFor(id);
    final uniform = _uniformValueFor(id);
    final missingCount = skills.length - values.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PersonAvatar(_name(row), url: profile?['avatar_url'], size: 50),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _name(row),
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [
                      if (row['team'] != null) _team(widget.match, row['team']),
                      profile?['primary_position'] ??
                          member?['guest_position'] ??
                          'ORT',
                    ].join(' · '),
                    style: TextStyle(color: c.secondary),
                  ),
                  _statPills(id),
                ],
              ),
            ),
            if (avg != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: c.tint(c.accent),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                ),
                child: Text(_number(avg), style: board(22, color: c.accent)),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Panel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.zap, size: 16, color: c.accent),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Hızlı puanla',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Tüm özellikleri tek dokunuşla doldurur.',
                style: TextStyle(fontSize: 12.5, color: c.muted),
              ),
              const SizedBox(height: 10),
              TenPointPicker(
                value: uniform,
                enabled: !_submitting,
                onChanged: (n) => _quickFill(id, n),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Özellik bazlı ince ayar (1–10 puan):',
          style: TextStyle(color: c.secondary, fontSize: 14),
        ),
        if (_showMissing && missingCount > 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.tint(c.warning),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.warning.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.triangleAlert, size: 16, color: c.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Devam etmek için eksik $missingCount özelliği puanla veya Atla ile geç.',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        _gap,
        for (final skill in skills.entries) ...[
          Builder(
            builder: (context) {
              final missing = _showMissing && values[skill.key] == null;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: missing ? c.tint(c.warning) : c.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: missing ? c.warning : c.line,
                    width: missing ? 1.5 : 1,
                  ),
                ),
                child: TenPointPicker(
                  label: skill.value,
                  value: values[skill.key],
                  enabled: !_submitting,
                  onChanged: (n) => _setSkill(id, skill.key, n),
                ),
              );
            },
          ),
        ],
        if (!players.any(_done))
          TextButton(
            onPressed: _submitting
                ? null
                : () async {
                    try {
                      await _submit(skipAll: true);
                    } catch (e) {
                      if (mounted) toast(context, errorText(e));
                    }
                  },
            child: const Text('Puan vermeden bitir'),
          ),
        Text(
          'Oyların gizli kalır. Yalnızca ortalamalar ve toplam oy sayısı açıklanır.',
          style: TextStyle(color: c.secondary, fontSize: 13.5),
        ),
      ],
    );
  }

  Widget _fastList() {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Her oyuncu için tek dokunuşla 1–10 puan ver. İstersen İnce ayar ile 5 özelliği ayrı ayrı düzenleyebilirsin.',
          style: TextStyle(color: c.secondary, fontSize: 14),
        ),
        _gap,
        for (final row in players)
          Builder(
            builder: (context) {
              final id = row['member_id'] as String;
              final values = _scores[id]!;
              final member = row['group_members'] as Json?;
              final profile = member?['profiles'];
              final avg = _averageFor(id);
              final uniform = _uniformValueFor(id);
              final isExpanded = _expanded.contains(id);
              final partial = _partial(row);

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Panel(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PersonAvatar(
                            _name(row),
                            url: profile?['avatar_url'],
                            size: 40,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _name(row),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  [
                                    if (row['team'] != null)
                                      _team(widget.match, row['team']),
                                    profile?['primary_position'] ??
                                        member?['guest_position'] ??
                                        'ORT',
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.secondary,
                                  ),
                                ),
                                _statPills(id),
                              ],
                            ),
                          ),
                          if (avg != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: c.tint(c.accent),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: c.accent.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                '${_number(avg)} / 10',
                                style: board(16, color: c.accent),
                              ),
                            )
                          else if (partial)
                            Text(
                              '${values.length}/5 eksik',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: c.warning,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TenPointPicker(
                        value: uniform,
                        enabled: !_submitting,
                        onChanged: (n) => _quickFill(id, n),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 38),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              foregroundColor: c.secondary,
                            ),
                            onPressed: () => setState(() {
                              if (isExpanded) {
                                _expanded.remove(id);
                              } else {
                                _expanded.add(id);
                              }
                            }),
                            icon: Icon(
                              isExpanded
                                  ? LucideIcons.chevronUp
                                  : LucideIcons.slidersHorizontal,
                              size: 15,
                            ),
                            label: Text(isExpanded ? 'Gizle' : 'İnce ayar'),
                          ),
                          const Spacer(),
                          if (values.isNotEmpty)
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 38),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                foregroundColor: c.secondary,
                              ),
                              onPressed: _submitting
                                  ? null
                                  : () => setState(() {
                                      if (_mvp == id) _mvp = null;
                                      values.clear();
                                      _changed = true;
                                    }),
                              child: const Text('Temizle'),
                            ),
                        ],
                      ),
                      if (isExpanded) ...[
                        const Divider(height: 16),
                        for (final skill in skills.entries) ...[
                          TenPointPicker(
                            label: skill.value,
                            value: values[skill.key],
                            enabled: !_submitting,
                            onChanged: (n) => _setSkill(id, skill.key, n),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _review() {
    final c = context.c;
    final partials = players.where(_partial).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'İstersen puanladığın bir oyuncuyu maçın oyuncusu (MVP) seç. Puanları düzenlemek için kaleme dokun.',
          style: TextStyle(color: c.secondary),
        ),
        if (partials.isNotEmpty) ...[
          _gap,
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.tint(c.warning),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.warning.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.triangleAlert, size: 17, color: c.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${partials.length} oyuncu yarım puanlandı. Tamamlanmayan oyuncular gönderilmez.',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () {
                    final idx = players.indexOf(partials.first);
                    if (idx >= 0) {
                      setState(() {
                        _fastMode = false;
                        _index = idx;
                        _showMissing = true;
                      });
                    }
                  },
                  child: const Text('Tamamla'),
                ),
              ],
            ),
          ),
        ],
        _gap,
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, p) in players.indexed)
                Builder(
                  builder: (context) {
                    final id = p['member_id'] as String;
                    final member = p['group_members'] as Json?;
                    final profile = member?['profiles'];
                    final done = _done(p);
                    final partial = _partial(p);
                    final isMvp = _mvp == id;
                    final avg = _averageFor(id);

                    void toggleMvp() {
                      if (_submitting || !done) return;
                      unawaited(HapticFeedback.selectionClick());
                      setState(() {
                        _mvp = isMvp ? null : id;
                        _changed = true;
                      });
                    }

                    return DecoratedBox(
                      decoration: BoxDecoration(
                        border: i > 0
                            ? Border(top: BorderSide(color: c.line))
                            : null,
                      ),
                      child: ListTile(
                        tileColor: partial || isMvp ? c.tint(c.warning) : null,
                        onTap: done ? toggleMvp : null,
                        leading: PersonAvatar(
                          _name(p),
                          url: profile?['avatar_url'],
                          size: 36,
                        ),
                        title: Text(
                          _name(p),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: done
                            ? Text(
                                '${_number(avg!)} / 10',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: c.secondary,
                                ),
                              )
                            : partial
                            ? Text(
                                'Eksik puan (${_scores[id]!.length}/5) · tamamlanmalı',
                                style: TextStyle(
                                  color: c.warning,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : const Text('Puan verilmedi'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (done)
                              Semantics(
                                button: true,
                                selected: isMvp,
                                label: '${_name(p)} MVP seç',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: toggleMvp,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isMvp ? c.warning : c.field,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: isMvp ? c.warning : c.strong,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          LucideIcons.award,
                                          size: 14,
                                          color: isMvp
                                              ? (c.dark
                                                    ? c.ground
                                                    : Colors.white)
                                              : c.secondary,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'MVP',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: isMvp
                                                ? (c.dark
                                                      ? c.ground
                                                      : Colors.white)
                                                : c.secondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            IconButton(
                              tooltip: '${_name(p)} puanlarını düzenle',
                              icon: const Icon(LucideIcons.pencil, size: 18),
                              onPressed: _submitting
                                  ? null
                                  : () => setState(() {
                                      _fastMode = false;
                                      _direction = -1;
                                      _index = i;
                                      _showMissing = partial;
                                    }),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results(this.players, this.weights);
  final List<Json> players;
  final Json weights;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, p) in players.indexed)
            DecoratedBox(
              decoration: BoxDecoration(
                border: i > 0 ? Border(top: BorderSide(color: c.line)) : null,
              ),
              child: ListTile(
                onTap: () => _details(context, p),
                leading: PersonAvatar(
                  p['display_name'],
                  url: p['avatar_url'],
                  size: 36,
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p['display_name'],
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (p['is_mvp'] == true)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(
                          LucideIcons.trophy,
                          size: 16,
                          color: c.warning,
                        ),
                      ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TenPointBar(
                        value: (p['avg_rating'] as num?)?.toDouble(),
                        height: 6,
                        decimals: 1,
                        accentColor: p['is_mvp'] == true ? c.warning : null,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${_number((p['avg_rating'] as num?) ?? 0)} / 10  ·  ${p['mvp_votes']} MVP oyu',
                        style: TextStyle(fontSize: 12.5, color: c.secondary),
                      ),
                    ],
                  ),
                ),
                trailing: Text(
                  '${_number(p['total_points'] as num, 2)} puan',
                  style: board(17, color: c.ink),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _details(BuildContext context, Json p) {
    final avg = (p['avg_rating'] as num?)?.toDouble() ?? 0;
    final items = [
      ('Oy ortalaması (10 üzerinden)', avg, 'rating'),
      ('Gol', (p['goals'] as num?) ?? 0, 'goal'),
      ('Asist', (p['assists'] as num?) ?? 0, 'assist'),
      ('Galibiyet', p['won'] == true ? 1 : 0, 'win'),
      ('MVP oy oranı', (p['mvp_vote_share'] as num?) ?? 0, 'mvp_vote_share'),
    ];
    sheet<void>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            p['display_name'],
            trailing: Text('${_number(avg)} / 10', style: board(20)),
          ),
          const SizedBox(height: 8),
          TenPointBar(value: avg, decimals: 1, showValue: false),
          _gap,
          for (final (label, value, key) in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              subtitle: Text(
                '${_number(value, 2)} × ${_number((weights[key] as num?) ?? 0, 2)}',
              ),
              trailing: Text(
                _number(value * ((weights[key] as num?) ?? 0), 2),
                style: board(17),
              ),
            ),
          const Divider(),
          SectionTitle(
            'Toplam',
            trailing: Text(
              '${_number(p['total_points'] as num, 2)} puan',
              style: board(20),
            ),
          ),
        ],
      ),
    );
  }
}
