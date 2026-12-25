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
  required bool assistsEnabled,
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
    _Ballot(match, targets, saved, matchGoals, assistsEnabled),
  );
  if (changed == true && context.mounted) {
    toast(context, 'Tercihin kaydedildi.');
  }
  return changed == true;
}

class _Ballot extends StatefulWidget {
  const _Ballot(
    this.match,
    this.players,
    this.saved,
    this.goals,
    this.assistsEnabled,
  );
  final Json match;
  final bool assistsEnabled;
  final List<Json> players, saved, goals;
  @override
  State<_Ballot> createState() => _BallotState();
}

/// The three phases of a ballot, shown in the step indicator.
enum _BallotStage { rate, mvp, review }

class _BallotState extends State<_Ballot> {
  /// Genel puan (1–10), the one required rating per player.
  final _overall = <String, int>{};

  /// Optional detail. Only sent when all five skills are set.
  final _detail = <String, Map<String, int>>{};
  late final Map<String, _Tally> _stats = _memberStats(widget.goals);
  final _detailOpen = <String>{};
  final _overallWarning = GlobalKey();
  final _detailWarning = GlobalKey();
  String? _mvp;
  int _index = 0;
  int _direction = 1;
  bool _showMissing = false;
  bool _showPartial = false;
  bool _changed = false;
  bool _submitting = false;

  List<Json> get players => widget.players;
  int get _mvpStep => players.length;
  int get _reviewStep => players.length + 1;
  _BallotStage get _stage => _index < players.length
      ? _BallotStage.rate
      : _index == _mvpStep
      ? _BallotStage.mvp
      : _BallotStage.review;

  bool _rated(Json row) => _overall.containsKey(row['member_id']);
  bool _partial(Json row) {
    final len = _detail[row['member_id']]!.length;
    return len > 0 && len < skills.length;
  }

  bool _fullDetail(String id) => _detail[id]!.length == skills.length;
  bool get _anyRated => players.any(_rated);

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
      _detailOpen.add(id);
      final saved = widget.saved
          .where((r) => r['target_member_id'] == id)
          .firstOrNull;
      final values = saved?['attributes'];
      final detail = <String, int>{
        for (final key in skills.keys)
          if (values?[key] is int && values[key] >= 1 && values[key] <= 10)
            key: values[key] as int,
      };
      _detail[id] = detail.length == skills.length ? detail : {};
      final score = saved?['score'];
      if (score is num && score >= 1 && score <= 10) {
        _overall[id] = score.round();
      } else if (_detail[id]!.isNotEmpty) {
        final total = _detail[id]!.values.reduce((a, b) => a + b);
        _overall[id] = (total / skills.length).round();
      }
      if (saved?['is_mvp_vote'] == true && _overall.containsKey(id)) {
        _mvp = id;
      }
    }
    final first = players.indexWhere((row) => !_rated(row));
    _index = first < 0 ? _reviewStep : first;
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
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() {
      _detail[id]![key] = score;
      if (_detail[id]!.length == skills.length) _showPartial = false;
      _changed = true;
    });
  }

  void _dropDetail(String id) {
    setState(() {
      _detail[id]!.clear();
      _showPartial = false;
      _changed = true;
    });
  }

  void _stepTo(int next) {
    // Nobody rated means nobody to pick as MVP, so that step is skipped.
    if (next == _mvpStep && !_anyRated) {
      next = next >= _index ? _reviewStep : players.length - 1;
    }
    setState(() {
      _direction = next >= _index ? 1 : -1;
      _index = next;
      _showMissing = false;
      _showPartial = false;
    });
  }

  void _advance() {
    final current = players[_index];
    if (!_rated(current)) {
      unawaited(HapticFeedback.lightImpact());
      setState(() => _showMissing = true);
      _revealWarning(_overallWarning);
      return;
    }
    if (_partial(current)) {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _showPartial = true;
        _detailOpen.add(current['member_id'] as String);
      });
      _revealWarning(_detailWarning);
      return;
    }
    _stepTo(_index + 1);
  }

  void _revealWarning(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final warning = key.currentContext;
      if (warning == null) return;
      Scrollable.ensureVisible(
        warning,
        alignment: key == _detailWarning ? 0.8 : 0.4,
        duration: MediaQuery.disableAnimationsOf(warning)
            ? Duration.zero
            : const Duration(milliseconds: 180),
      );
    });
  }

  void _skip() {
    final prevIndex = _index;
    final row = players[prevIndex];
    final id = row['member_id'] as String;
    final prevOverall = _overall[id];
    final prevDetail = Map<String, int>.from(_detail[id]!);
    final prevMvp = _mvp;
    final playerLabel = _name(row);
    setState(() {
      if (_mvp == id) _mvp = null;
      _overall.remove(id);
      _detail[id]!.clear();
      _changed = true;
      _direction = 1;
      _index++;
      _showMissing = false;
      _showPartial = false;
    });
    if (_index == _mvpStep && !_anyRated) setState(() => _index = _reviewStep);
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
                if (prevOverall != null) _overall[id] = prevOverall;
                _detail[id]!
                  ..clear()
                  ..addAll(prevDetail);
                _mvp = prevMvp;
                _direction = -1;
                _index = prevIndex;
                _showMissing = false;
                _showPartial = false;
              });
            },
          ),
        ),
      );
  }

  Future<void> _submit({bool skipAll = false}) async {
    final selected = skipAll ? <Json>[] : players.where(_rated).toList();
    if (selected.isEmpty &&
        (widget.saved.isNotEmpty || _anyRated) &&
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
                'overall': _overall[row['member_id']],
                // A half-filled detail is never sent, only the Genel puan.
                'attributes': _fullDetail(row['member_id'])
                    ? Map.of(_detail[row['member_id']]!)
                    : null,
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

  Future<void> _skipAll() async {
    try {
      await _submit(skipAll: true);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  String _position(Json row) {
    final member = row['group_members'] as Json?;
    return member?['profiles']?['primary_position'] ??
        member?['guest_position'] ??
        'ORT';
  }

  Widget _chip(
    String text, {
    IconData? icon,
    bool highlight = false,
    double size = 14,
  }) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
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
          if (icon != null) ...[
            Icon(icon, size: size + 1.5, color: highlight ? c.accent : c.muted),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w700,
                color: highlight ? c.accent : c.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _statChips(String memberId) {
    final t = _stats[memberId];
    if (t == null) return const [];
    return [
      if (t.goals > 0)
        _chip('${t.goals} gol', icon: LucideIcons.goal, highlight: true),
      if (widget.assistsEnabled && t.assists > 0)
        _chip('${t.assists} asist', icon: LucideIcons.footprints),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final stage = _stage;
    final count = players.where(_rated).length;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return PopScope<bool>(
      canPop: !_changed && !_submitting,
      onPopInvokedWithResult: _exit,
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: stage == _BallotStage.rate ? 72 : null,
          titleSpacing: stage == _BallotStage.rate ? 0 : null,
          leading: IconButton(
            tooltip: 'Geri',
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () => Navigator.maybePop(context),
          ),
          title: switch (stage) {
            _BallotStage.rate => _playerHeader(players[_index]),
            _BallotStage.mvp => const Text('Maçın oyuncusu'),
            _BallotStage.review => const Text('Oylarını gözden geçir'),
          },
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
                      _steps(stage),
                      const SizedBox(height: 12),
                      Text(
                        '$count / ${players.length} oyuncu puanlandı',
                        style: TextStyle(
                          color: c.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: count / players.length,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: const Cubic(0.23, 1, 0.32, 1),
                  switchOutCurve: const Cubic(0.23, 1, 0.32, 1),
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.topCenter,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, animation) {
                    if (reduceMotion) return child;
                    final slide = Tween<Offset>(
                      begin: Offset(_direction * 0.03, 0),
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
                    child: _constrainWidth(switch (stage) {
                      _BallotStage.rate => _rate(players[_index]),
                      _BallotStage.mvp => _mvpPicker(),
                      _BallotStage.review => _review(),
                    }),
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
              child: _constrainWidth(_bottomBar(stage, count)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(_BallotStage stage, int count) {
    switch (stage) {
      case _BallotStage.review:
        return ActionButton(
          count == 0 ? 'Puan vermeden bitir' : 'Oylarımı gönder',
          icon: LucideIcons.check,
          loading: _submitting,
          onPressed: _submitting ? null : _submit,
        );
      case _BallotStage.mvp:
        return Row(
          children: [
            IconButton(
              tooltip: 'Önceki oyuncu',
              icon: const Icon(LucideIcons.chevronLeft),
              onPressed: _submitting ? null : () => _stepTo(players.length - 1),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: ActionButton(
                _mvp == null ? 'MVP seçmeden devam et' : 'Devam et',
                secondary: _mvp == null,
                icon: LucideIcons.arrowRight,
                onPressed: _submitting
                    ? null
                    : () async => _stepTo(_reviewStep),
              ),
            ),
          ],
        );
      case _BallotStage.rate:
        final last = _index == players.length - 1;
        return Row(
          children: [
            if (_index > 0)
              IconButton(
                tooltip: 'Önceki oyuncu',
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: _submitting ? null : () => _stepTo(_index - 1),
              ),
            TextButton(
              onPressed: _submitting ? null : _skip,
              child: const Text('Atla'),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: ActionButton(
                last ? 'MVP seçimine geç' : 'Sonraki oyuncu',
                secondary: !_rated(players[_index]),
                onPressed: _submitting ? null : () async => _advance(),
              ),
            ),
          ],
        );
    }
  }

  /// "Puanlar · MVP · Gönder" progress with tappable steps.
  Widget _steps(_BallotStage stage) {
    final c = context.c;
    final current = stage.index;
    final compact =
        MediaQuery.textScalerOf(context).scale(15) * 19 >
        MediaQuery.sizeOf(context).width - 32;
    Widget step(int i, String label, VoidCallback? onTap) {
      final active = i == current;
      final done = i < current;
      final tone = active || done ? c.accent : c.muted;
      return Expanded(
        child: Semantics(
          button: onTap != null,
          selected: active,
          label: 'Adım ${i + 1} / 3: $label',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _submitting ? null : onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: active || done ? c.accent : c.pressed,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!compact) ...[
                        if (done)
                          Icon(LucideIcons.check, size: 14, color: tone)
                        else
                          Text('${i + 1}', style: board(15, color: tone)),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: active ? c.ink : c.secondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        step(0, 'Puanlar', () {
          if (current == 0) return;
          final first = players.indexWhere((p) => !_rated(p));
          _stepTo(first < 0 ? players.length - 1 : first);
        }),
        const SizedBox(width: 8),
        step(
          1,
          'MVP',
          _anyRated && current != 1 ? () => _stepTo(_mvpStep) : null,
        ),
        const SizedBox(width: 8),
        step(2, 'Gönder', current == 2 ? null : () => _stepTo(_reviewStep)),
      ],
    );
  }

  Widget _warning(String text, {Widget? action}) {
    final c = context.c;
    return Container(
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
              text,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: c.ink,
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }

  Widget _playerHeader(Json row) {
    final c = context.c;
    final member = row['group_members'] as Json?;
    final profile = member?['profiles'];
    final side = row['team'] as String?;
    final kitHex = side == null
        ? null
        : widget.match['team_${side.toLowerCase()}_color'] as String?;
    final kit = kitHex == null ? null : _color(kitHex);
    final ring = kit == null
        ? c.strong
        : (needsKitRing(kit, c.dark) ? c.secondary : kit);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ring, width: 3),
          ),
          child: PersonAvatar(
            _name(row),
            url: profile?['avatar_url'],
            size: 46,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            _name(row),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w700,
              height: 1.12,
            ),
          ),
        ),
        const SizedBox(width: 12),
      ],
    );
  }

  Widget _genelBlock(String id) {
    final c = context.c;
    final value = _overall[id];
    final missing = _showMissing && value == null;
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: missing ? c.tint(c.warning) : c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: missing
              ? c.warning
              : value != null
              ? c.accent.withValues(alpha: 0.5)
              : c.strong,
          width: missing || value != null ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                flex: 2,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Genel puan',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (value == null) _chip('Zorunlu'),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Semantics(
                    label: value == null
                        ? 'Genel puan seçilmedi'
                        : 'Seçilen genel puan: $value / 10',
                    excludeSemantics: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          value?.toString() ?? '–',
                          style: board(
                            48,
                            color: value == null ? c.muted : c.accent,
                          ),
                        ),
                        Text(' /10', style: board(20, color: c.muted)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Semantics(
            container: true,
            label: 'Genel puan',
            child: TenPointPicker(
              value: value,
              large: true,
              enabled: !_submitting,
              onChanged: (n) => _setOverall(id, n),
            ),
          ),
          if (missing) ...[
            const SizedBox(height: 12),
            Row(
              key: _overallWarning,
              children: [
                Icon(LucideIcons.triangleAlert, size: 17, color: c.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Devam etmek için genel puan seç ya da Atla ile geç.',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailSection(String id) {
    final c = context.c;
    final values = _detail[id]!;
    final open = _detailOpen.contains(id);
    final partial = values.isNotEmpty && values.length < skills.length;
    final subtitle = values.isEmpty
        ? 'Hız, şut, pas, defans ve fizik'
        : values.length == skills.length
        ? 'Beş özellik de seçildi'
        : '${values.length} / ${skills.length} özellik puanlandı';
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _showPartial && partial ? c.warning : c.strong,
          width: _showPartial && partial ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: () => setState(() {
                if (open) {
                  _detailOpen.remove(id);
                } else {
                  _detailOpen.add(id);
                }
              }),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Detaylı puan (isteğe bağlı)',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 15,
                                color: partial ? c.warning : c.secondary,
                                fontWeight: partial
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 24,
                        color: c.ink,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (open) ...[
            Divider(height: 1, color: c.line),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_showPartial && partial) ...[
                    _warning(
                      'Detay yarım kaldı. Eksik puanları tamamla ya da detayı kaldır.',
                    ),
                    TextButton(
                      key: _detailWarning,
                      onPressed: () => _dropDetail(id),
                      child: const Text('Detayı kaldır'),
                    ),
                    const SizedBox(height: 12),
                  ],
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
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: c.secondary,
                        ),
                        onPressed: _submitting ? null : () => _dropDetail(id),
                        icon: const Icon(LucideIcons.x, size: 16),
                        label: const Text('Detayı temizle'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rate(Json row) {
    final c = context.c;
    final id = row['member_id'] as String;
    final side = row['team'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (side != null) _TeamName(side, widget.match),
            PositionTag(_position(row)),
            ..._statChips(id),
          ],
        ),
        _gap,
        _genelBlock(id),
        _gap,
        _detailSection(id),
        const SizedBox(height: 16),
        if (!_anyRated)
          TextButton(
            onPressed: _submitting ? null : _skipAll,
            child: const Text('Puan vermeden bitir'),
          ),
        Text(
          'Oyların gizli kalır. Yalnızca ortalamalar ve toplam oy sayısı açıklanır.',
          style: TextStyle(color: c.secondary, fontSize: 13.5),
        ),
      ],
    );
  }

  Widget _mvpCard(Json row, double width) {
    final c = context.c;
    final id = row['member_id'] as String;
    final profile = (row['group_members'] as Json?)?['profiles'];
    final selected = _mvp == id;
    final stats = _contributions(_stats[id], assists: widget.assistsEnabled);
    final ink = c.dark ? c.ground : Colors.white;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final score = _overall[id]!;
    return SizedBox(
      width: width,
      child: Semantics(
        button: true,
        selected: selected,
        label: '${_name(row)}, genel puan $score, maçın oyuncusu olarak seç',
        excludeSemantics: true,
        child: PressableScale(
          enabled: !_submitting,
          scale: 0.97,
          child: AnimatedContainer(
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              color: selected ? c.tint(c.warning) : c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? c.warning : c.line,
                width: selected ? 2.5 : 1,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _submitting
                    ? null
                    : () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          _mvp = selected ? null : id;
                          _changed = true;
                        });
                      },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 176),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 16, 10, 12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            PersonAvatar(
                              _name(row),
                              url: profile?['avatar_url'],
                              size: 68,
                            ),
                            if (selected)
                              Positioned(
                                right: -8,
                                top: -8,
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: c.warning,
                                    border: Border.all(
                                      color: c.surface,
                                      width: 2,
                                    ),
                                  ),
                                  child: Icon(
                                    LucideIcons.crown,
                                    size: 16,
                                    color: ink,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _name(row),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(
                                'Genel ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: c.secondary,
                                ),
                              ),
                            ),
                            Text(
                              '$score',
                              style: board(
                                26,
                                color: selected ? c.warning : c.accent,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          stats,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _mvpPicker() {
    final c = context.c;
    final rated = players.where(_rated).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.tint(c.warning),
                border: Border.all(color: c.warning.withValues(alpha: 0.5)),
              ),
              child: Icon(LucideIcons.award, color: c.warning),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Maçın oyuncusu kim?',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Puan verdiğin oyunculardan birine dokun. İstersen seçmeden de devam edebilirsin.',
          style: TextStyle(color: c.secondary),
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, box) {
            final minWidth = MediaQuery.textScalerOf(context).scale(142);
            final columns = ((box.maxWidth + 12) / (minWidth + 12))
                .floor()
                .clamp(1, 3);
            final width = (box.maxWidth - 12 * (columns - 1)) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [for (final row in rated) _mvpCard(row, width)],
            );
          },
        ),
        const SizedBox(height: 16),
        Text(
          'MVP seçimin de gizli kalır.',
          style: TextStyle(color: c.secondary, fontSize: 13.5),
        ),
      ],
    );
  }

  Widget _mvpSummary() {
    final c = context.c;
    final row = players.where((p) => p['member_id'] == _mvp).firstOrNull;
    if (row == null) {
      return Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Icon(LucideIcons.award, color: c.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'MVP seçilmedi',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: c.secondary,
                ),
              ),
            ),
            if (_anyRated)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _submitting ? null : () => _stepTo(_mvpStep),
                child: const Text('Seç'),
              ),
          ],
        ),
      );
    }
    final profile = (row['group_members'] as Json?)?['profiles'];
    final id = row['member_id'] as String;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
      decoration: BoxDecoration(
        color: c.tint(c.warning),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.warning, width: 2),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              PersonAvatar(_name(row), url: profile?['avatar_url'], size: 64),
              Positioned(
                right: -6,
                top: -6,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.warning,
                    border: Border.all(color: c.ground, width: 2),
                  ),
                  child: Icon(
                    LucideIcons.crown,
                    size: 15,
                    color: c.dark ? c.ground : Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _name(row),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(LucideIcons.award, size: 15, color: c.warning),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Maçın oyuncusu',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: c.warning,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Genel puanın ${_overall[id]} / 10',
                  style: TextStyle(fontSize: 13.5, color: c.secondary),
                ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _submitting ? null : () => _stepTo(_mvpStep),
            child: const Text('Değiştir'),
          ),
        ],
      ),
    );
  }

  Widget _review() {
    final c = context.c;
    final partials = players.where(_partial).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _mvpSummary(),
        if (partials.isNotEmpty) ...[
          _gap,
          _warning(
            '${partials.length} oyuncuda detaylı puan yarım kaldı. Bu oyuncular için yalnızca genel puan gönderilir.',
            action: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () {
                final idx = players.indexOf(partials.first);
                setState(() {
                  _direction = -1;
                  _index = idx;
                  _showPartial = true;
                  _detailOpen.add(partials.first['member_id'] as String);
                });
                _revealWarning(_detailWarning);
              },
              child: const Text('Düzelt'),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, p) in players.indexed)
                Builder(
                  builder: (context) {
                    final id = p['member_id'] as String;
                    final profile = (p['group_members'] as Json?)?['profiles'];
                    final rated = _rated(p);
                    final isMvp = _mvp == id;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        border: i > 0
                            ? Border(top: BorderSide(color: c.line))
                            : null,
                      ),
                      child: ListTile(
                        minVerticalPadding: 10,
                        onTap: _submitting
                            ? null
                            : () => setState(() {
                                _direction = -1;
                                _index = i;
                                _showMissing = false;
                                _showPartial = false;
                              }),
                        leading: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            PersonAvatar(
                              _name(p),
                              url: profile?['avatar_url'],
                              size: 44,
                            ),
                            if (isMvp)
                              Positioned(
                                right: -5,
                                top: -5,
                                child: Container(
                                  width: 20,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: c.warning,
                                    border: Border.all(
                                      color: c.surface,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Icon(
                                    LucideIcons.crown,
                                    size: 11,
                                    color: c.dark ? c.ground : Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        title: Text(
                          _name(p),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: rated
                            ? Text(
                                _fullDetail(id)
                                    ? 'Detaylı puan var'
                                    : _partial(p)
                                    ? 'Detay yarım · gönderilmez'
                                    : 'Yalnızca genel puan',
                                style: TextStyle(
                                  color: _partial(p) ? c.warning : c.secondary,
                                ),
                              )
                            : const Text('Puan verilmedi'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (rated)
                              Text(
                                '${_overall[id]}',
                                style: board(
                                  30,
                                  color: isMvp ? c.warning : c.accent,
                                ),
                              )
                            else
                              Text('–', style: board(30, color: c.muted)),
                            const SizedBox(width: 6),
                            Icon(
                              LucideIcons.pencil,
                              size: 17,
                              color: c.secondary,
                              semanticLabel: '${_name(p)} puanlarını düzenle',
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
        const SizedBox(height: 16),
        Text(
          'Oyların gizli kalır. Yalnızca ortalamalar ve toplam oy sayısı açıklanır.',
          style: TextStyle(color: c.secondary, fontSize: 13.5),
        ),
      ],
    );
  }
}

class _Results extends StatefulWidget {
  const _Results(this.players, this.weights);
  final List<Json> players;
  final Json weights;

  @override
  State<_Results> createState() => _ResultsState();
}

class _ResultsState extends State<_Results> {
  String _metric = 'total_points';

  @override
  Widget build(BuildContext context) {
    final assists = context.club.enabled('assists');
    final metrics = {
      'total_points': 'Toplam puan',
      'avg_rating': 'Oy ortalaması',
      'goals': 'Gol',
      if (assists) 'assists': 'Asist',
      'mvp_votes': 'MVP oyu',
    };
    final metric = metrics.containsKey(_metric) ? _metric : 'total_points';
    final players = widget.players.indexed.toList();
    num value(Json p) => (p[metric] as num?) ?? 0;
    // The published order includes the server's tie-breaks and unrounded totals.
    if (metric != 'total_points') {
      players.sort((a, b) {
        final order = value(b.$2).compareTo(value(a.$2));
        return order != 0 ? order : a.$1.compareTo(b.$1);
      });
    }
    final rows = <Widget>[];
    var rank = 0;
    for (final (i, (_, player)) in players.indexed) {
      if (i == 0 ||
          metric == 'total_points' ||
          value(player) != value(players[i - 1].$2)) {
        rank = i + 1;
      }
      if (i > 0) rows.add(const Divider());
      rows.add(_row(context, player, rank, metric, assists));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RankingOptions<String>(
          options: metrics,
          selected: metric,
          onSelected: (value) => setState(() => _metric = value),
        ),
        _gap,
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: rows),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    Json p,
    int rank,
    String metric,
    bool assists,
  ) {
    final c = context.c;
    final mvp = p['is_mvp'] == true;
    final goals = (p['goals'] as num?)?.toInt() ?? 0;
    final passes = (p['assists'] as num?)?.toInt() ?? 0;
    final values = {
      'total_points': '${_number(p['total_points'] as num, 2)} puan',
      'avg_rating': 'Oy ortalaması ${_number(p['avg_rating'] ?? 0, 2)}',
      if (goals > 0 || metric == 'goals') 'goals': '$goals gol',
      if (assists && (passes > 0 || metric == 'assists'))
        'assists': '$passes asist',
      'mvp_votes': '${p['mvp_votes'] ?? 0} MVP oyu',
    };
    final primary = values.remove(metric)!;
    return Semantics(
      button: true,
      child: Ink(
        color: mvp ? c.tint(c.warning) : c.surface,
        child: InkWell(
          onTap: () => _details(context, p),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '$rank.',
                      semanticsLabel: '$rank. sıra',
                      style: board(25, color: mvp ? c.warning : c.ink),
                    ),
                    const SizedBox(width: 10),
                    PersonAvatar(
                      p['display_name'],
                      url: p['avatar_url'],
                      size: 38,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            p['display_name'],
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (mvp)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.crown,
                                  color: c.warning,
                                  size: 18,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'MVP',
                                  style: TextStyle(
                                    color: c.warning,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      primary,
                      style: board(23, color: mvp ? c.warning : c.ink),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Flexible(
                          child: Text(
                            'Puan detayı',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(LucideIcons.chevronRight, size: 18, color: c.ink),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 14,
                  runSpacing: 2,
                  children: [
                    for (final value in values.values)
                      Text(
                        value,
                        style: TextStyle(
                          color: c.secondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _details(BuildContext context, Json p) {
    final weights = widget.weights;
    final avg = (p['avg_rating'] as num?)?.toDouble() ?? 0;
    final items = [
      ('Oy ortalaması (10 üzerinden)', avg, 'rating'),
      ('Gol', (p['goals'] as num?) ?? 0, 'goal'),
      if (context.club.enabled('assists'))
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
