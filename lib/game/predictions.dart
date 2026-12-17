part of 'game.dart';

class _MatchPredictionsCard extends StatefulWidget {
  const _MatchPredictionsCard({required this.match, required this.roster});

  final Json match;
  final List<Json> roster;

  @override
  State<_MatchPredictionsCard> createState() => _MatchPredictionsCardState();
}

class _MatchPredictionsCardState extends State<_MatchPredictionsCard> {
  List<Json> _predictions = const [];
  bool _loading = true;
  bool _saving = false;
  bool _editing = false;
  int _scoreA = 3;
  int _scoreB = 3;
  String? _mvpId;
  String? _topScorerId;

  bool get _locked {
    final status = widget.match['status'] as String?;
    if (status == 'completed' || status == 'cancelled') return true;
    final raw = widget.match['kickoff_at'] as String?;
    final kickoff = raw != null ? DateTime.tryParse(raw) : null;
    if (kickoff != null && !kickoff.isAfter(DateTime.now().toUtc())) {
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_MatchPredictionsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.match['id'] != widget.match['id'] ||
        oldWidget.match['status'] != widget.match['status'] ||
        oldWidget.match['voting_revealed_at'] !=
            widget.match['voting_revealed_at']) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final me = context.clubRead.memberId;
      final rows = await db
          .from('match_predictions')
          .select(
            'id,member_id,pred_score_a,pred_score_b,pred_mvp_member_id,'
            'pred_top_scorer_id,points_awarded,breakdown,updated_at,'
            'group_members!match_predictions_member_id_fkey('
            'id,guest_name,is_guest,profiles(display_name,avatar_url))',
          )
          .eq('group_id', widget.match['group_id'])
          .eq('match_id', widget.match['id'])
          .order('points_awarded', ascending: false, nullsFirst: false)
          .order('updated_at', ascending: true);
      if (!mounted) return;
      final list = rows.cast<Json>();
      final mine = list.where((r) => r['member_id'] == me).firstOrNull;
      setState(() {
        _predictions = list;
        if (mine != null) {
          _scoreA = (mine['pred_score_a'] as num?)?.toInt() ?? 3;
          _scoreB = (mine['pred_score_b'] as num?)?.toInt() ?? 3;
          _mvpId = mine['pred_mvp_member_id'] as String?;
          _topScorerId = mine['pred_top_scorer_id'] as String?;
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _predictions = const [];
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await db.rpc(
        'rpc_upsert_match_prediction',
        params: {
          'p_match_id': widget.match['id'],
          'p_score_a': _scoreA,
          'p_score_b': _scoreB,
          'p_mvp_member_id': _mvpId,
          'p_top_scorer_id': _topScorerId,
        },
      );
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      toast(context, 'Maç iddian kaydedildi.');
      setState(() => _editing = false);
      await _load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final me = context.club.memberId;
    final locked = _locked;
    final mine = _predictions.where((r) => r['member_id'] == me).firstOrNull;
    final mainRoster = widget.roster
        .where((r) => r['status'] == 'main')
        .toList();
    final names = {for (final r in widget.roster) r['member_id']: _name(r)};

    if (_loading) return const SizedBox.shrink();
    if (locked && _predictions.isEmpty) return const SizedBox.shrink();

    Widget scoreStepper(String side, int value, ValueChanged<int> onChange) =>
        Row(
          children: [
            Expanded(child: _TeamName(side, widget.match)),
            IconButton(
              tooltip: '${_team(widget.match, side)} tahmin azalt',
              onPressed: value > 0 && !_saving
                  ? () {
                      unawaited(HapticFeedback.selectionClick());
                      onChange(value - 1);
                    }
                  : null,
              icon: const Icon(LucideIcons.minus, size: 18),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '$value',
                textAlign: TextAlign.center,
                style: board(28),
              ),
            ),
            IconButton(
              tooltip: '${_team(widget.match, side)} tahmin artır',
              onPressed: value < 50 && !_saving
                  ? () {
                      unawaited(HapticFeedback.selectionClick());
                      onChange(value + 1);
                    }
                  : null,
              icon: const Icon(LucideIcons.plus, size: 18),
            ),
          ],
        );

    Widget playerSelect({
      required String label,
      required String? value,
      required ValueChanged<String?> onChanged,
    }) {
      final validValue = mainRoster.any((r) => r['member_id'] == value)
          ? value
          : null;
      return DropdownButtonFormField<String?>(
        initialValue: validValue,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('Seçilmedi'),
          ),
          for (final r in mainRoster)
            DropdownMenuItem<String?>(
              value: r['member_id'] as String,
              child: Text(_name(r), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _saving ? null : onChanged,
      );
    }

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.flame, size: 18, color: c.accent),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Maç iddiası',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              if (locked)
                Text(
                  '${_predictions.length} tahmin',
                  style: TextStyle(fontSize: 13, color: c.secondary),
                )
              else if (mine != null && !_editing)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => setState(() => _editing = true),
                  child: const Text('Düzenle'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (!locked) ...[
            if (mine != null && !_editing) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.field,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.accent.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            "${_team(widget.match, 'A')} ${mine['pred_score_a']} – ${mine['pred_score_b']} ${_team(widget.match, 'B')}",
                            style: board(22, color: c.ink),
                          ),
                        ),
                        Icon(
                          LucideIcons.circleCheck,
                          size: 18,
                          color: c.success,
                        ),
                      ],
                    ),
                    if (mine['pred_mvp_member_id'] != null ||
                        mine['pred_top_scorer_id'] != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (mine['pred_mvp_member_id'] != null)
                            'MVP: ${names[mine['pred_mvp_member_id']] ?? 'Oyuncu'}',
                          if (mine['pred_top_scorer_id'] != null)
                            'Gol kralı: ${names[mine['pred_top_scorer_id']] ?? 'Oyuncu'}',
                        ].join('  ·  '),
                        style: TextStyle(fontSize: 13, color: c.secondary),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      'Tahminin gizli tutulur. Maç başladığında herkesin tahmini açılır.',
                      style: TextStyle(fontSize: 12.5, color: c.muted),
                    ),
                  ],
                ),
              ),
            ] else ...[
              Text(
                'Skoru, maçın oyuncusunu ve gol kralını tahmin et. Tam skor 5, fark 3, sonuç 2, MVP 3, gol kralı 2 puan!',
                style: TextStyle(fontSize: 13.5, color: c.secondary),
              ),
              const SizedBox(height: 10),
              scoreStepper('A', _scoreA, (v) => setState(() => _scoreA = v)),
              scoreStepper('B', _scoreB, (v) => setState(() => _scoreB = v)),
              if (mainRoster.isNotEmpty) ...[
                const SizedBox(height: 10),
                playerSelect(
                  label: 'Maçın oyuncusu (MVP) tahmini',
                  value: _mvpId,
                  onChanged: (v) => setState(() => _mvpId = v),
                ),
                const SizedBox(height: 10),
                playerSelect(
                  label: 'Gol kralı tahmini',
                  value: _topScorerId,
                  onChanged: (v) => setState(() => _topScorerId = v),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  if (mine != null) ...[
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() => _editing = false),
                      child: const Text('Vazgeç'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: ActionButton(
                      mine == null ? 'Tahminimi kaydet' : 'Tahmini güncelle',
                      icon: LucideIcons.check,
                      loading: _saving,
                      onPressed: _saving ? null : _save,
                    ),
                  ),
                ],
              ),
            ],
          ] else ...[
            for (final (i, p) in _predictions.indexed)
              Builder(
                builder: (context) {
                  final member = (p['group_members'] as Json?) ?? const {};
                  final predictor = playerName(member);
                  final pts = (p['points_awarded'] as num?)?.toInt();
                  final reason = (p['breakdown'] as Json?)?['score_reason'];
                  final isExact = reason == 'exact';
                  final badgeColor = pts == null
                      ? c.muted
                      : isExact || pts >= 5
                      ? c.success
                      : pts >= 2
                      ? c.warning
                      : c.muted;
                  final subParts = [
                    if (p['pred_mvp_member_id'] != null)
                      'MVP: ${names[p['pred_mvp_member_id']] ?? 'Oyuncu'}',
                    if (p['pred_top_scorer_id'] != null)
                      'Gol: ${names[p['pred_top_scorer_id']] ?? 'Oyuncu'}',
                  ];
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      border: i > 0
                          ? Border(top: BorderSide(color: c.line))
                          : null,
                    ),
                    child: Row(
                      children: [
                        PersonAvatar(
                          predictor,
                          url: member['profiles']?['avatar_url'],
                          size: 32,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                predictor,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (subParts.isNotEmpty)
                                Text(
                                  subParts.join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: c.secondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          "${p['pred_score_a']}–${p['pred_score_b']}",
                          style: board(19, color: c.ink),
                        ),
                        if (pts != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: c.tint(badgeColor),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: badgeColor.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              '+${pts}p',
                              style: board(14, color: badgeColor),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}
