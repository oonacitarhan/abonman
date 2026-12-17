part of 'game.dart';

bool _rateable(Json row, String voter) {
  if (row['status'] != 'main' || row['member_id'] == voter) return false;
  // The voting RPC uses the keeper status recorded at full time.
  final wasKeeper = row['was_keeper'];
  if (wasKeeper is bool) return !wasKeeper;
  final member = row['group_members'];
  final position =
      member?['profiles']?['primary_position'] ?? member?['guest_position'];
  return row['slot_type'] != 'gk' && position != 'KL';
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
            'member_id,status,slot_type,was_keeper,team,group_members(guest_name,guest_position,profiles(display_name,avatar_url,primary_position))',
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
        .select('target_member_id,score,attributes,is_mvp_vote')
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

/// Plain-language anchor for an overall 1–10 match rating.
String _overallLabel(int score) => switch (score) {
  <= 2 => 'Kötü günündeydi',
  <= 4 => 'Zayıf kaldı',
  <= 6 => 'İdare eder',
  <= 8 => 'İyi oynadı',
  9 => 'Çok iyiydi',
  _ => 'Maçın yıldızı',
};

Color _overallColor(Palette c, num score) =>
    score < 5 ? c.danger : (score < 7 ? c.warning : c.accent);

const _ease = Cubic(0.23, 1, 0.32, 1);

class _BallotState extends State<_Ballot> {
  final _overall = <String, int>{};
  final _scores = <String, Map<String, int>>{};
  late final Map<String, _Tally> _stats = _memberStats(widget.goals);
  final _detailed = <String>{};
  String? _mvp;
  int _index = 0;
  int _direction = 1;
  bool _showMissing = false;
  bool _changed = false;
  bool _submitting = false;

  List<Json> get players => widget.players;
  String _id(Json row) => row['member_id'] as String;
  bool _done(Json row) => _overall.containsKey(_id(row));
  bool _partialSkills(Json row) {
    final len = _scores[_id(row)]!.length;
    return len > 0 && len < skills.length;
  }

  Map<String, int>? _skillsFor(Json row) {
    final values = _scores[_id(row)]!;
    return values.length == skills.length ? values : null;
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
      final id = _id(row);
      final saved = widget.saved
          .where((r) => r['target_member_id'] == id)
          .firstOrNull;
      final values = saved?['attributes'];
      _scores[id] = {
        for (final key in skills.keys)
          if (values?[key] is int && values[key] >= 1 && values[key] <= 10)
            key: values[key] as int,
      };
      final score = saved?['score'];
      if (score is num) {
        _overall[id] = score.round().clamp(1, 10);
      }
      if (_scores[id]!.isNotEmpty) _detailed.add(id);
      if (saved?['is_mvp_vote'] == true) _mvp = id;
    }
    final first = players.indexWhere((row) => !_done(row));
    _index = first < 0 ? players.length : first;
  }

  void _setOverall(String id, int score) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() {
      _overall[id] = score;
      _showMissing = false;
      _changed = true;
    });
  }

  void _setSkill(String id, String key, int score) {
    setState(() {
      _scores[id]![key] = score;
      _changed = true;
    });
  }

  void _toggleMvp(String id) {
    if (_submitting) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _mvp = _mvp == id ? null : id;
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
    if (!_done(players[_index])) {
      unawaited(HapticFeedback.lightImpact());
      setState(() => _showMissing = true);
      return;
    }
    _stepTo(_index + 1);
  }

  void _skip() {
    final prevIndex = _index;
    final row = players[prevIndex];
    final id = _id(row);
    final prevScores = Map<String, int>.from(_scores[id]!);
    final prevOverall = _overall[id];
    final prevMvp = _mvp;
    final playerLabel = _name(row);
    setState(() {
      if (_mvp == id) _mvp = null;
      _scores[id]!.clear();
      _overall.remove(id);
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
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _scores[id]!
                  ..clear()
                  ..addAll(prevScores);
                if (prevOverall != null) _overall[id] = prevOverall;
                _mvp = prevMvp;
                _direction = -1;
                _index = prevIndex;
              });
            },
          ),
        ),
      );
  }

  Future<void> _submit({bool skipAll = false}) async {
    final selected = skipAll ? <Json>[] : players.where(_done).toList();
    final partials = selected.where(_partialSkills).toList();
    if (partials.isNotEmpty &&
        !await confirm(
          context,
          'Özellik puanları yarım kaldı',
          '${partials.length} oyuncunun özellik puanları eksik. Genel puanlar gönderilir, yarım kalan özellik puanları kaydedilmez.',
          label: 'Yine de gönder',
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
                'target_member_id': _id(row),
                'overall': _overall[_id(row)],
                'attributes': _skillsFor(row),
                'is_mvp_vote': _id(row) == _mvp,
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
    Widget pill(IconData icon, String text, {bool highlight = false}) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: highlight ? c.tint(c.accent) : c.field,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: highlight ? c.accent.withValues(alpha: 0.35) : c.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: highlight ? c.accent : c.secondary),
              const SizedBox(width: 4),
              Text(
                text,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: highlight ? c.accent : c.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (t.goals > 0)
            pill(LucideIcons.goal, '${t.goals} gol', highlight: true),
          if (t.assists > 0) pill(LucideIcons.footprints, '${t.assists} asist'),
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
    final mvpRow = players.where((p) => _id(p) == _mvp).firstOrNull;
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
          title: Text(review ? 'Maçın oyuncusu' : 'Oyuncuları puanla'),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              _constrainWidth(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  child: _progress(review, count),
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  switchInCurve: _ease,
                  switchOutCurve: _ease,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, animation) {
                    if (reduceMotion) return child;
                    final slide = Tween<Offset>(
                      begin: Offset(_direction * 0.04, 0),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: slide, child: child),
                    );
                  },
                  child: SingleChildScrollView(
                    key: ValueKey(_index),
                    padding: _pad,
                    child: _constrainWidth(
                      review ? _mvpStep(count) : _rate(players[_index]),
                    ),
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
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (mvpRow != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    LucideIcons.trophy,
                                    size: 16,
                                    color: c.warning,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Maçın oyuncusu: ${_name(mvpRow)}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ActionButton(
                            count == 0
                                ? 'Puan vermeden bitir'
                                : mvpRow == null
                                ? 'MVP seçmeden gönder'
                                : 'Oylarımı gönder',
                            icon: LucideIcons.check,
                            secondary: count > 0 && mvpRow == null,
                            loading: _submitting,
                            onPressed: _submitting ? null : _submit,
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
                                  ? 'MVP seçimine geç'
                                  : 'Sonraki oyuncu',
                              icon: _index == players.length - 1
                                  ? LucideIcons.trophy
                                  : null,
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

  Widget _progress(bool review, int count) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                review
                    ? '$count / ${players.length} oyuncuya puan verdin'
                    : '${_index + 1}. oyuncu · toplam ${players.length}',
                style: TextStyle(
                  color: c.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (!review)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: c.warning),
                onPressed: _submitting ? null : () => _stepTo(players.length),
                icon: const Icon(LucideIcons.trophy, size: 16),
                label: const Text('MVP seç'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final (i, p) in players.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: _ease,
                    height: 5,
                    decoration: BoxDecoration(
                      color: _done(p)
                          ? c.accent
                          : (i == _index ? c.secondary : c.pressed),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Icon(
              LucideIcons.trophy,
              size: 15,
              color: _mvp != null
                  ? c.warning
                  : (review ? c.secondary : c.muted),
            ),
          ],
        ),
      ],
    );
  }

  Widget _rate(Json row) {
    final c = context.c;
    final id = _id(row);
    final member = row['group_members'] as Json?;
    final profile = member?['profiles'];
    final overall = _overall[id];
    final tone = overall == null ? c.muted : _overallColor(c, overall);
    final side = row['team'] as String?;
    final kit = side == null
        ? null
        : _color(widget.match['team_${side.toLowerCase()}_color'] as String?);
    final missing = _showMissing && overall == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                PersonAvatar(_name(row), url: profile?['avatar_url'], size: 64),
                if (kit != null)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: kit,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.ground, width: 3),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _name(row),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (side != null) _team(widget.match, side),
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
            if (_mvp == id)
              Tooltip(
                message: 'Maçın oyuncusu seçimin',
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.tint(c.warning),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(LucideIcons.trophy, size: 18, color: c.warning),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: _ease,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          decoration: BoxDecoration(
            color: missing ? c.tint(c.warning) : c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: missing ? c.warning : c.line,
              width: missing ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Genel puan',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          missing
                              ? 'Devam etmek için bir puan seç ya da Atla.'
                              : overall == null
                              ? 'Bu maçtaki performansı nasıldı?'
                              : _overallLabel(overall),
                          style: TextStyle(
                            fontWeight: overall == null
                                ? FontWeight.w400
                                : FontWeight.w700,
                            color: missing
                                ? c.ink
                                : (overall == null ? c.secondary : tone),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    overall?.toString() ?? '–',
                    style: board(54, color: tone).copyWith(height: 0.95),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 6),
                    child: Text('/10', style: board(17, color: c.muted)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _OverallMeter(
                value: overall,
                enabled: !_submitting,
                onChanged: (n) => _setOverall(id, n),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _skillPanel(id),
        _gap,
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(LucideIcons.lock, size: 14, color: c.muted),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Oyların gizli kalır. Yalnızca ortalamalar ve toplam oy sayısı açıklanır.',
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _skillPanel(String id) {
    final c = context.c;
    final open = _detailed.contains(id);
    final values = _scores[id]!;
    final partial = values.isNotEmpty && values.length < skills.length;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: _ease,
      alignment: Alignment.topCenter,
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: partial ? c.warning : c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => setState(() {
                  open ? _detailed.remove(id) : _detailed.add(id);
                }),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.slidersHorizontal,
                        size: 18,
                        color: c.secondary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Özellik puanları',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              values.isEmpty
                                  ? 'İsteğe bağlı · oyuncu kartını günceller'
                                  : partial
                                  ? '${values.length}/5 seçildi · kaydetmek için beşini de seç'
                                  : '5/5 seçildi · oyuncu kartına işlenecek',
                              style: TextStyle(
                                fontSize: 13,
                                color: partial ? c.warning : c.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 20,
                        color: c.secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: c.line),
                    const SizedBox(height: 12),
                    for (final skill in skills.entries) ...[
                      TenPointPicker(
                        label: skill.value,
                        value: values[skill.key],
                        enabled: !_submitting,
                        onChanged: (n) => _setSkill(id, skill.key, n),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (values.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _submitting
                              ? null
                              : () => setState(() {
                                  values.clear();
                                  _changed = true;
                                }),
                          child: const Text('Özellik puanlarını temizle'),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _mvpStep(int count) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: c.tint(c.warning),
                shape: BoxShape.circle,
                border: Border.all(color: c.warning.withValues(alpha: 0.4)),
              ),
              child: Icon(LucideIcons.trophy, size: 26, color: c.warning),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Maçın oyuncusu kim?',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Puan verdiğin oyunculardan birini seç. Oyun gizli kalır.',
                    style: TextStyle(color: c.secondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, bounds) {
            final columns = bounds.maxWidth >= 520 ? 3 : 2;
            const spacing = 10.0;
            final width = (bounds.maxWidth - spacing * (columns - 1)) / columns;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final (i, p) in players.indexed)
                  SizedBox(width: width, child: _mvpTile(p, i)),
              ],
            );
          },
        ),
        if (count < players.length) ...[
          _gap,
          Text(
            'Puan vermediğin oyuncular gönderilmez. Puanlamak için kartına dokun.',
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        ],
      ],
    );
  }

  Widget _mvpTile(Json p, int index) {
    final c = context.c;
    final id = _id(p);
    final done = _done(p);
    final selected = _mvp == id;
    final overall = _overall[id];
    final profile = (p['group_members'] as Json?)?['profiles'];
    final goals = _stats[id]?.goals ?? 0;
    final gold = c.warning;
    return Semantics(
      button: true,
      selected: selected,
      label: done
          ? '${_name(p)}, maçın oyuncusu olarak seç'
          : '${_name(p)}, puanlanmadı, puan ver',
      child: PressableScale(
        enabled: !_submitting,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: _ease,
          decoration: BoxDecoration(
            color: selected ? c.tint(gold) : c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? gold : c.line,
              width: selected ? 2 : 1,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _submitting
                  ? null
                  : done
                  ? () => _toggleMvp(id)
                  : () => _stepTo(index),
              child: Stack(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 16, 10, 12),
                    child: Column(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Opacity(
                              opacity: done ? 1 : 0.55,
                              child: PersonAvatar(
                                _name(p),
                                url: profile?['avatar_url'],
                                size: 56,
                              ),
                            ),
                            if (selected)
                              Positioned(
                                right: -6,
                                top: -6,
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: gold,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: c.surface,
                                      width: 2,
                                    ),
                                  ),
                                  child: Icon(
                                    LucideIcons.trophy,
                                    size: 13,
                                    color: kitInk(gold),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _name(p),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (done)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '$overall',
                                style: board(
                                  20,
                                  color: _overallColor(c, overall!),
                                ),
                              ),
                              Text(
                                ' /10',
                                style: TextStyle(fontSize: 12, color: c.muted),
                              ),
                              if (goals > 0) ...[
                                const SizedBox(width: 8),
                                Icon(
                                  LucideIcons.goal,
                                  size: 13,
                                  color: c.secondary,
                                ),
                                Text(
                                  ' $goals',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: c.secondary,
                                  ),
                                ),
                              ],
                            ],
                          )
                        else
                          Text(
                            'Puan ver',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: c.accent,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (done)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconButton(
                        tooltip: '${_name(p)} puanını düzenle',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          LucideIcons.pencil,
                          size: 15,
                          color: c.muted,
                        ),
                        onPressed: _submitting ? null : () => _stepTo(index),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ten rising bars for the overall 1–10 rating. Tap a bar or drag across.
class _OverallMeter extends StatelessWidget {
  const _OverallMeter({
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final int? value;
  final ValueChanged<int> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tone = value == null ? c.accent : _overallColor(c, value!);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    return LayoutBuilder(
      builder: (context, bounds) {
        void pick(double dx) {
          final n = (dx / bounds.maxWidth * 10).ceil().clamp(1, 10);
          if (n == value) return;
          unawaited(HapticFeedback.selectionClick());
          onChanged(n);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: enabled ? (d) => pick(d.localPosition.dx) : null,
          onHorizontalDragStart: enabled
              ? (d) => pick(d.localPosition.dx)
              : null,
          onHorizontalDragUpdate: enabled
              ? (d) => pick(d.localPosition.dx)
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (int n = 1; n <= 10; n++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: value == n,
                    label: 'Genel puan $n / 10',
                    excludeSemantics: true,
                    onTap: enabled ? () => onChanged(n) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: duration,
                            curve: _ease,
                            height: 24 + n * 5.5,
                            decoration: BoxDecoration(
                              color: value != null && n <= value!
                                  ? tone.withValues(
                                      alpha: n == value ? 1 : 0.55,
                                    )
                                  : c.field,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: value != null && n <= value!
                                    ? tone
                                    : c.line,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '$n',
                            style: board(
                              15,
                              color: n == value ? tone : c.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Results extends StatelessWidget {
  const _Results(this.players, this.weights);
  final List<Json> players;
  final Json weights;

  Widget _podium(BuildContext context) {
    final c = context.c;
    const ranks = [1, 0, 2];
    const heights = [72.0, 100.0, 54.0];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (slot, rank) in ranks.indexed)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Semantics(
                button: true,
                label:
                    '${rank + 1}. ${players[rank]['display_name']}, ${_number(players[rank]['total_points'] as num, 1)} puan',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _details(context, players[rank]),
                  child: Column(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          PersonAvatar(
                            players[rank]['display_name'],
                            url: players[rank]['avatar_url'],
                            size: rank == 0 ? 60 : 48,
                          ),
                          if (players[rank]['is_mvp'] == true)
                            Positioned(
                              right: -5,
                              top: -5,
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: c.warning,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: c.ground, width: 2),
                                ),
                                child: Icon(
                                  LucideIcons.trophy,
                                  size: 12,
                                  color: kitInk(c.warning),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        players[rank]['display_name'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${_number(players[rank]['total_points'] as num, 1)} puan',
                        style: board(15, color: c.secondary),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: heights[slot],
                        width: double.infinity,
                        alignment: Alignment.topCenter,
                        padding: const EdgeInsets.only(top: 6),
                        decoration: BoxDecoration(
                          color: rank == 0 ? c.tint(c.accent) : c.field,
                          border: Border.all(
                            color: rank == 0
                                ? c.accent.withValues(alpha: 0.4)
                                : c.line,
                          ),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(10),
                          ),
                        ),
                        child: Text(
                          '${rank + 1}',
                          style: board(
                            rank == 0 ? 30 : 24,
                            color: rank == 0 ? c.accent : c.secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final list = Panel(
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
                      if (((p['mvp_votes'] as num?) ?? 0) > 0) ...[
                        const SizedBox(height: 3),
                        Text(
                          '${p['mvp_votes']} MVP oyu',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.warning,
                          ),
                        ),
                      ],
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
    if (players.length < 3) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_podium(context), const SizedBox(height: 14), list],
    );
  }

  void _details(BuildContext context, Json p) {
    final avg = (p['avg_rating'] as num?)?.toDouble() ?? 0;
    final items = [
      ('Genel puan ortalaması', avg, 'rating'),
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
