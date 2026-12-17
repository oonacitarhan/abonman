part of 'game.dart';

class LiveScorePage extends StatefulWidget {
  const LiveScorePage({
    super.key,
    required this.match,
    required this.roster,
    required this.initialGoals,
    required this.assistsEnabled,
  });

  final Json match;
  final List<Json> roster;
  final List<Json> initialGoals;
  final bool assistsEnabled;

  @override
  State<LiveScorePage> createState() => _LiveScorePageState();
}

class _LiveScorePageState extends State<LiveScorePage> {
  late int _scoreA = (widget.match['score_a'] as num?)?.toInt() ?? 0;
  late int _scoreB = (widget.match['score_b'] as num?)?.toInt() ?? 0;
  late List<Json> _goals = List<Json>.from(widget.initialGoals);
  DateTime? _startedAt;
  Timer? _clockTimer;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    final raw = widget.match['live_started_at'] as String?;
    _startedAt = raw != null ? DateTime.tryParse(raw)?.toUtc() : null;
    _startTickerIfNeeded();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  void _startTickerIfNeeded() {
    if (_startedAt == null || _clockTimer != null) return;
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Duration get _elapsed {
    if (_startedAt == null) return Duration.zero;
    final diff = DateTime.now().toUtc().difference(_startedAt!);
    return diff.isNegative ? Duration.zero : diff;
  }

  int? get _currentMinute =>
      _startedAt == null ? null : _elapsed.inMinutes.clamp(0, 180);

  String get _clockLabel {
    final totalSecs = _elapsed.inSeconds;
    final mins = (totalSecs ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSecs % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _reloadGoals() async {
    try {
      final rows = await db
          .from('match_goals')
          .select('id,team,scorer_member_id,assist_member_id,minute,created_at')
          .eq('group_id', widget.match['group_id'])
          .eq('match_id', widget.match['id'])
          .order('created_at', ascending: true);
      if (mounted) setState(() => _goals = rows.cast<Json>());
    } catch (_) {
      // Keep local view on transient fetch failure.
    }
  }

  Future<void> _recordGoal(String side) async {
    if (_busy) return;
    unawaited(HapticFeedback.mediumImpact());
    final picked = await sheet<({String? scorer, String? assister})>(
      context,
      _QuickGoalPickerSheet(
        match: widget.match,
        side: side,
        roster: widget.roster,
        assistsEnabled: widget.assistsEnabled,
        minute: _currentMinute,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final Json result = await db.rpc(
        'rpc_record_live_goal',
        params: {
          'p_match_id': widget.match['id'],
          'p_team': side,
          'p_scorer_member_id': picked.scorer,
          'p_assister_member_id': picked.assister,
          'p_minute': _currentMinute,
        },
      );
      if (!mounted) return;
      final startedRaw = result['live_started_at'] as String?;
      setState(() {
        _scoreA = (result['score_a'] as num?)?.toInt() ?? _scoreA;
        _scoreB = (result['score_b'] as num?)?.toInt() ?? _scoreB;
        if (startedRaw != null) {
          _startedAt = DateTime.tryParse(startedRaw)?.toUtc() ?? _startedAt;
        }
        _changed = true;
      });
      _startTickerIfNeeded();
      await _reloadGoals();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undoLast() async {
    if (_busy) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _busy = true);
    try {
      final Json result = await db.rpc(
        'rpc_undo_last_live_goal',
        params: {'p_match_id': widget.match['id']},
      );
      if (!mounted) return;
      setState(() {
        _scoreA = (result['score_a'] as num?)?.toInt() ?? _scoreA;
        _scoreB = (result['score_b'] as num?)?.toInt() ?? _scoreB;
        _changed = true;
      });
      toast(context, 'Son gol geri alındı.');
      await _reloadGoals();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = {for (final r in widget.roster) r['member_id']: _name(r)};
    final darkTheme = abonmanTheme(Brightness.dark);
    final c = const Palette(true);
    final colorA = _color(widget.match['team_a_color'] as String?);
    final colorB = _color(widget.match['team_b_color'] as String?);

    Widget scoreTapButton(String side, Color kitColor) {
      final ring = needsKitRing(kitColor, true);
      return Expanded(
        child: PressableScale(
          enabled: !_busy,
          haptic: true,
          child: Material(
            color: c.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: c.strong, width: 1.2),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _busy ? null : () => _recordGoal(side),
              child: Container(
                constraints: const BoxConstraints(minHeight: 80),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: kitColor,
                            border: Border.all(
                              color: ring ? c.secondary : c.strong,
                              width: ring ? 1.5 : 1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('+1', style: board(26, color: c.accent)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _team(widget.match, side),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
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

    return Theme(
      data: darkTheme,
      child: PopScope<bool>(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) Navigator.pop(context, _changed);
        },
        child: Scaffold(
          backgroundColor: c.ground,
          appBar: AppBar(
            backgroundColor: c.ground,
            leading: IconButton(
              tooltip: 'Geri',
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => Navigator.pop(context, _changed),
            ),
            title: const Text('Canlı skor'),
            actions: [
              if (_startedAt == null)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _startedAt = DateTime.now().toUtc());
                    _startTickerIfNeeded();
                  },
                  icon: Icon(LucideIcons.play, size: 16, color: c.accent),
                  label: Text(
                    'Süreyi başlat',
                    style: TextStyle(color: c.accent),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: _pad,
              child: _constrainWidth(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: c.line),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: c.field,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: c.line),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.timer,
                                  size: 14,
                                  color: _startedAt != null
                                      ? c.accent
                                      : c.muted,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _startedAt != null
                                      ? _clockLabel
                                      : 'Süre başlamadı',
                                  style: board(
                                    17,
                                    color: _startedAt != null
                                        ? c.accent
                                        : c.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _TeamPill('A', widget.match),
                                ),
                              ),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: _TeamPill('B', widget.match),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$_scoreA  –  $_scoreB',
                              style: board(72, color: c.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        scoreTapButton('A', colorA),
                        const SizedBox(width: 12),
                        scoreTapButton('B', colorB),
                      ],
                    ),
                    _gap,
                    ActionButton(
                      'Son golü geri al',
                      icon: LucideIcons.undo2,
                      secondary: true,
                      loading: _busy,
                      onPressed: _busy || (_scoreA == 0 && _scoreB == 0)
                          ? null
                          : _undoLast,
                    ),
                    if (_goals.isNotEmpty) ...[
                      _section,
                      _GoalTimelineStrip(
                        match: widget.match,
                        goals: _goals,
                        names: names,
                        assistsEnabled: widget.assistsEnabled,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickGoalPickerSheet extends StatefulWidget {
  const _QuickGoalPickerSheet({
    required this.match,
    required this.side,
    required this.roster,
    required this.assistsEnabled,
    required this.minute,
  });

  final Json match;
  final String side;
  final List<Json> roster;
  final bool assistsEnabled;
  final int? minute;

  @override
  State<_QuickGoalPickerSheet> createState() => _QuickGoalPickerSheetState();
}

class _QuickGoalPickerSheetState extends State<_QuickGoalPickerSheet> {
  String? _scorer;
  String? _assister;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final teamPlayers = widget.roster
        .where((r) => r['status'] == 'main' && r['team'] == widget.side)
        .toList();
    final pool = teamPlayers.isNotEmpty
        ? teamPlayers
        : widget.roster.where((r) => r['status'] == 'main').toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _TeamName(widget.side, widget.match)),
            if (widget.minute != null)
              Text("${widget.minute}'", style: board(20, color: c.accent)),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Golü atanı seç (isteğe bağlı) veya doğrudan golü kaydet.',
          style: TextStyle(fontSize: 13.5, color: c.secondary),
        ),
        _gap,
        if (pool.isNotEmpty) ...[
          Text(
            'Gol',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: c.secondary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in pool)
                ChoiceChip(
                  label: Text(_name(r)),
                  selected: _scorer == r['member_id'],
                  onSelected: (selected) {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() {
                      _scorer = selected ? r['member_id'] as String : null;
                      if (_assister == _scorer) _assister = null;
                    });
                  },
                ),
            ],
          ),
          if (widget.assistsEnabled && _scorer != null) ...[
            const SizedBox(height: 14),
            Text(
              'Asist (isteğe bağlı)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: c.secondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in pool)
                  if (r['member_id'] != _scorer)
                    ChoiceChip(
                      label: Text(_name(r)),
                      selected: _assister == r['member_id'],
                      onSelected: (selected) {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() {
                          _assister = selected
                              ? r['member_id'] as String
                              : null;
                        });
                      },
                    ),
              ],
            ),
          ],
          const SizedBox(height: 16),
        ],
        ActionButton(
          _scorer != null ? 'Golü kaydet' : 'İsimsiz gol kaydet',
          icon: LucideIcons.check,
          onPressed: () async =>
              Navigator.pop(context, (scorer: _scorer, assister: _assister)),
        ),
      ],
    );
  }
}

class _GoalTimelineStrip extends StatelessWidget {
  const _GoalTimelineStrip({
    required this.match,
    required this.goals,
    required this.names,
    required this.assistsEnabled,
  });

  final Json match;
  final List<Json> goals;
  final Map<dynamic, String> names;
  final bool assistsEnabled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (goals.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Gol akışı'),
        const SizedBox(height: 8),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, g) in goals.indexed)
                Builder(
                  builder: (context) {
                    final side = g['team'] as String? ?? 'A';
                    final color = _color(
                      match['team_${side.toLowerCase()}_color'] as String?,
                    );
                    final ring = needsKitRing(color, c.dark);
                    final minute = g['minute'] as num?;
                    final scorerId = g['scorer_member_id'];
                    final assistId = g['assist_member_id'];
                    final scorer = scorerId != null
                        ? (names[scorerId] ?? 'Oyuncu')
                        : _team(match, side);
                    final assister = assistsEnabled && assistId != null
                        ? (names[assistId] ?? 'Oyuncu')
                        : null;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: i > 0
                            ? Border(top: BorderSide(color: c.line))
                            : null,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 34,
                            child: Text(
                              minute != null ? "${minute.toInt()}'" : '•',
                              style: board(
                                16,
                                color: minute != null ? c.accent : c.muted,
                              ),
                            ),
                          ),
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: color,
                              border: Border.all(
                                color: ring
                                    ? (c.dark ? c.secondary : c.strong)
                                    : c.strong,
                                width: ring ? 1.4 : 0.8,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              assister != null
                                  ? '$scorer  ←  $assister'
                                  : scorer,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            _team(match, side),
                            style: TextStyle(fontSize: 12.5, color: c.muted),
                          ),
                        ],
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
