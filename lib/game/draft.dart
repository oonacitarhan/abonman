part of 'game.dart';

class _CaptainDraftSetupSheet extends StatefulWidget {
  const _CaptainDraftSetupSheet({required this.match, required this.players});
  final Json match;
  final List<Footballer> players;

  @override
  State<_CaptainDraftSetupSheet> createState() =>
      _CaptainDraftSetupSheetState();
}

class _CaptainDraftSetupSheetState extends State<_CaptainDraftSetupSheet> {
  late String _captainA;
  late String _captainB;
  int _turnSeconds = 20;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    final suggested = _suggestCaptains(widget.players);
    _captainA = suggested.$1;
    _captainB = suggested.$2;
  }

  static (String, String) _suggestCaptains(List<Footballer> players) {
    final field = players.where((p) => !p.keeper).toList()
      ..sort((a, b) {
        final ov = b.overall.compareTo(a.overall);
        return ov != 0 ? ov : a.name.compareTo(b.name);
      });
    final pool = field.length >= 2 ? field : players;
    if (pool.length < 2) {
      final first = pool.firstOrNull?.member ?? '';
      return (first, first);
    }
    return (pool[0].member, pool[1].member);
  }

  Future<void> _start() async {
    if (_captainA == _captainB) {
      throw const FormatException('İki farklı kaptan seçmelisin.');
    }
    setState(() => _starting = true);
    try {
      final Json draft = await db.rpc(
        'rpc_start_captain_draft',
        params: {
          'p_match_id': widget.match['id'],
          'p_captain_a_member_id': _captainA,
          'p_captain_b_member_id': _captainB,
          'p_turn_seconds': _turnSeconds,
        },
      );
      if (mounted) Navigator.pop(context, draft);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final options = widget.players;
    Widget picker({
      required String label,
      required String side,
      required String value,
      required ValueChanged<String> onChanged,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _TeamName(side, widget.match),
            const SizedBox(width: 6),
            Text(
              '· $label',
              style: TextStyle(fontSize: 13, color: c.secondary),
            ),
          ],
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          items: [
            for (final p in options)
              DropdownMenuItem<String>(
                value: p.member,
                child: Text(
                  p.overall > 0
                      ? '${p.name} (${p.position} · ${_number(p.overall)})'
                      : '${p.name} (${p.position})',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _starting
              ? null
              : (next) {
                  if (next != null) onChanged(next);
                },
        ),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Kaptan draftı başlat'),
        const SizedBox(height: 4),
        Text(
          'İki kaptan yılan sırasıyla (A → B → B → A) sırayla oyuncu seçer. En dengeli iki kaptan otomatik önerildi.',
          style: TextStyle(fontSize: 14, color: c.secondary),
        ),
        _gap,
        picker(
          label: '1. Kaptan',
          side: 'A',
          value: _captainA,
          onChanged: (v) => setState(() {
            if (v == _captainB) _captainB = _captainA;
            _captainA = v;
          }),
        ),
        _gap,
        picker(
          label: '2. Kaptan',
          side: 'B',
          value: _captainB,
          onChanged: (v) => setState(() {
            if (v == _captainA) _captainA = _captainB;
            _captainB = v;
          }),
        ),
        _gap,
        Text(
          'Seçim süresi',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: c.secondary,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 15, label: Text('15 sn')),
            ButtonSegment(value: 20, label: Text('20 sn')),
            ButtonSegment(value: 30, label: Text('30 sn')),
            ButtonSegment(value: 45, label: Text('45 sn')),
          ],
          selected: {_turnSeconds},
          onSelectionChanged: _starting
              ? null
              : (s) => setState(() => _turnSeconds = s.first),
        ),
        const SizedBox(height: 16),
        ActionButton(
          'Draftı başlat',
          icon: LucideIcons.swords,
          loading: _starting,
          onPressed: _starting ? null : _start,
        ),
      ],
    );
  }
}

class _LiveDraftBoard extends StatefulWidget {
  const _LiveDraftBoard({
    required this.match,
    required this.draft,
    required this.players,
    required this.onDraftChanged,
    required this.onCompleted,
    required this.onCancelled,
  });

  final Json match;
  final Json draft;
  final List<Footballer> players;
  final ValueChanged<Json> onDraftChanged;
  final VoidCallback onCompleted;
  final VoidCallback onCancelled;

  @override
  State<_LiveDraftBoard> createState() => _LiveDraftBoardState();
}

class _LiveDraftBoardState extends State<_LiveDraftBoard> {
  Timer? _ticker;
  int _secondsLeft = 0;
  bool _picking = false;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _syncClock();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _syncClock(notify: true);
    });
  }

  @override
  void didUpdateWidget(_LiveDraftBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft['turn_deadline_at'] !=
            widget.draft['turn_deadline_at'] ||
        oldWidget.draft['pick_index'] != widget.draft['pick_index']) {
      _syncClock();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _syncClock({bool notify = false}) {
    final raw = widget.draft['turn_deadline_at'] as String?;
    final deadline = raw != null ? DateTime.tryParse(raw) : null;
    final next = deadline == null
        ? 0
        : math.max(0, deadline.difference(DateTime.now().toUtc()).inSeconds);
    if (next != _secondsLeft) {
      if (notify) {
        setState(() => _secondsLeft = next);
      } else {
        _secondsLeft = next;
      }
    }
  }

  Future<void> _pick({String? memberId, bool auto = false}) async {
    if (_picking) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _picking = true);
    try {
      final Json result = await db.rpc(
        'rpc_draft_pick',
        params: {
          'p_match_id': widget.match['id'],
          'p_member_id': memberId,
          'p_auto': auto,
        },
      );
      if (!mounted) return;
      if (result['status'] == 'completed') {
        unawaited(HapticFeedback.mediumImpact());
        toast(context, 'Kaptan draftı tamamlandı! Takımlar hazır.');
        widget.onCompleted();
      } else {
        widget.onDraftChanged(result);
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _cancel() async {
    if (_cancelling) return;
    if (!await confirm(
      context,
      'Kaptan draftı iptal edilsin mi?',
      'Mevcut draft seçimleri iptal edilecek ve normal takım kurulumuna dönülecek.',
      label: 'Draftı iptal et',
      danger: true,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _cancelling = true);
    try {
      await db.rpc(
        'rpc_cancel_captain_draft',
        params: {'p_match_id': widget.match['id']},
      );
      if (!mounted) return;
      toast(context, 'Kaptan draftı iptal edildi.');
      widget.onCancelled();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = context.club;
    final draft = widget.draft;
    final turnTeam = draft['turn_team'] as String? ?? 'A';
    final captainAId = draft['captain_a_member_id'] as String?;
    final captainBId = draft['captain_b_member_id'] as String?;
    final picks = (draft['picks'] as List? ?? const []).cast<Json>();
    final byMember = {for (final p in widget.players) p.member: p};

    final teamA = <Footballer>[
      if (captainAId != null && byMember[captainAId] != null)
        byMember[captainAId]!,
      for (final pick in picks)
        if (pick['team'] == 'A' && byMember[pick['member_id']] != null)
          byMember[pick['member_id']]!,
    ];
    final teamB = <Footballer>[
      if (captainBId != null && byMember[captainBId] != null)
        byMember[captainBId]!,
      for (final pick in picks)
        if (pick['team'] == 'B' && byMember[pick['member_id']] != null)
          byMember[pick['member_id']]!,
    ];
    final taken = {
      ?captainAId,
      ?captainBId,
      for (final pick in picks) pick['member_id'] as String,
    };
    final pool = widget.players.where((p) => !taken.contains(p.member)).toList()
      ..sort((a, b) {
        final ov = b.overall.compareTo(a.overall);
        return ov != 0 ? ov : a.name.compareTo(b.name);
      });

    final isCaptainA = club.memberId == captainAId;
    final isCaptainB = club.memberId == captainBId;
    final isMyTurn =
        (turnTeam == 'A' && isCaptainA) || (turnTeam == 'B' && isCaptainB);
    final canPick = isMyTurn || club.isAdmin;
    final activeCaptainName = turnTeam == 'A'
        ? (byMember[captainAId]?.name ?? _team(widget.match, 'A'))
        : (byMember[captainBId]?.name ?? _team(widget.match, 'B'));
    final balance = evaluate(teamA, teamB);
    final clockColor = _secondsLeft == 0
        ? c.danger
        : _secondsLeft <= 5
        ? c.warning
        : c.accent;

    Widget captainCard(String side, String? memberId, bool active) {
      final cap = memberId != null ? byMember[memberId] : null;
      final count = side == 'A' ? teamA.length : teamB.length;
      return Expanded(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: active ? c.tint(c.accent) : c.field,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? c.accent : c.line,
              width: active ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _TeamName(side, widget.match)),
                  Text(
                    '$count',
                    style: board(18, color: active ? c.accent : c.secondary),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                cap?.name ?? 'Kaptan',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                active ? 'Seçim sırası' : 'Bekliyor',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? c.accent : c.muted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.swords, size: 18, color: c.accent),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Canlı Kaptan Draftı',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: c.tint(clockColor),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: clockColor.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '$_secondsLeft sn',
                      style: board(17, color: clockColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  captainCard('A', captainAId, turnTeam == 'A'),
                  const SizedBox(width: 10),
                  captainCard('B', captainBId, turnTeam == 'B'),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isMyTurn
                          ? 'Senin sıran! Havuzdan bir oyuncu seç.'
                          : 'Sıra $activeCaptainName (${_team(widget.match, turnTeam)}) kaptanında.',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isMyTurn ? c.accent : c.secondary,
                      ),
                    ),
                  ),
                  Text(
                    'Denge %${balance.fairness}',
                    style: board(16, color: c.ink),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: balance.fairness / 100,
                  minHeight: 6,
                  backgroundColor: c.field,
                  valueColor: AlwaysStoppedAnimation(
                    balance.fairness >= 80
                        ? c.success
                        : balance.fairness >= 60
                        ? c.warning
                        : c.danger,
                  ),
                ),
              ),
              if (_secondsLeft == 0 && pool.isNotEmpty) ...[
                const SizedBox(height: 10),
                ActionButton(
                  'Süre doldu · Otomatik seç',
                  icon: LucideIcons.zap,
                  secondary: true,
                  loading: _picking,
                  onPressed: _picking ? null : () => _pick(auto: true),
                ),
              ],
            ],
          ),
        ),
        _gap,
        SectionTitle(
          'Oyuncu havuzu',
          trailing: Text(
            '${pool.length} kaldı',
            style: TextStyle(color: c.secondary),
          ),
        ),
        const SizedBox(height: 8),
        if (pool.isEmpty)
          Panel(
            child: Text(
              'Tüm oyuncular seçildi.',
              style: TextStyle(color: c.secondary),
            ),
          )
        else
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, p) in pool.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: i.isOdd ? c.field.withValues(alpha: 0.45) : null,
                      border: i > 0
                          ? Border(top: BorderSide(color: c.line))
                          : null,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: p.keeper ? c.tint(c.info) : c.field,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: p.keeper
                                  ? c.info.withValues(alpha: 0.4)
                                  : c.line,
                            ),
                          ),
                          child: Text(
                            p.position,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.keeper ? c.info : c.secondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                p.keeper
                                    ? 'Kaleci'
                                    : [
                                        if (p.overall > 0)
                                          'GEN ${_number(p.overall)}',
                                        if (p.recentAverage != null)
                                          'Form ${_number(p.recentAverage!)}',
                                      ].join(' · '),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: c.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (canPick)
                          FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(68, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            onPressed: _picking
                                ? null
                                : () => _pick(memberId: p.member),
                            child: const Text('Seç'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (picks.isNotEmpty) ...[
          _section,
          const SectionTitle('Seçilenler'),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final side in _sides) ...[
                if (side == 'B') const SizedBox(width: 10),
                Expanded(
                  child: Panel(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _TeamName(side, widget.match),
                        const SizedBox(height: 8),
                        for (final (idx, p)
                            in (side == 'A' ? teamA : teamB).indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Text(
                              idx == 0 ? '${p.name} (K)' : p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: idx == 0
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: idx == 0 ? c.ink : c.secondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        if (club.isAdmin) ...[
          _gap,
          ActionButton(
            'Draftı iptal et',
            icon: LucideIcons.x,
            secondary: true,
            danger: true,
            loading: _cancelling,
            onPressed: _cancelling ? null : _cancel,
          ),
        ],
      ],
    );
  }
}
