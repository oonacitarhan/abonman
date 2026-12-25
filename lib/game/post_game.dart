part of 'game.dart';

/// Opens a batch attendance checklist sheet wired to `rpc_set_match_attendance`.
/// Returns `true` if at least one player's attendance status was updated.
Future<bool> openBatchAttendanceSheet(
  BuildContext context,
  Json match,
  List<Json> roster,
) async {
  final eligible = roster
      .where((r) => r['status'] == 'main' || r['status'] == 'no_show')
      .toList();
  if (eligible.isEmpty) return false;
  final changed = await sheet<bool>(
    context,
    _BatchAttendanceSheet(match: match, rows: eligible),
  );
  return changed == true;
}

class PostGameTab extends StatefulWidget {
  const PostGameTab({
    super.key,
    required this.match,
    required this.roster,
    this.goals = const [],
    required this.refresh,
  });
  final Json match;
  final List<Json> roster, goals;
  final FutureOr<void> Function() refresh;
  @override
  State<PostGameTab> createState() => _PostGameTabState();
}

/// One server summary and voting deadline for all tabs of the current match.
class MatchVoting extends StatefulWidget {
  const MatchVoting({
    super.key,
    required this.match,
    required this.roster,
    required this.child,
  });

  final Json match;
  final List<Json> roster;
  final Widget child;

  static bool _available(Json match, Club club) =>
      match['group_id'] == club.id &&
      match['status'] == 'completed' &&
      (match['voting_closes_at'] != null ||
          match['voting_revealed_at'] != null);

  @override
  State<MatchVoting> createState() => _MatchVotingState();
}

class _MatchVotingState extends State<MatchVoting> {
  Future<Json>? _summary;
  Timer? _deadline;
  Json get match => widget.match;

  String _contentSignature(Json m, List<Json> r) {
    final players =
        r
            .map(
              (row) =>
                  "${row['id']}|${row['member_id']}|${row['team']}|${row['status']}|${row['slot_type']}",
            )
            .toList()
          ..sort();
    return [
      m['group_id'],
      m['id'],
      m['status'],
      m['updated_at'],
      m['score_a'],
      m['score_b'],
      m['voting_closes_at'],
      m['voting_revealed_at'],
      m['mvp_member_id'],
      m['live_started_at'],
      players.join(','),
    ].join('::');
  }

  Future<Json> _fetchSummary() async => db.rpc<Json>(
    'rpc_get_match_voting_summary',
    params: {'p_match_id': match['id']},
  );

  void refresh() => setState(_reload);

  void _reload() {
    _summary = MatchVoting._available(match, context.clubRead)
        ? _fetchSummary()
        : null;
    _deadline?.cancel();
    if (_summary != null &&
        match['voting_closes_at'] != null &&
        match['voting_revealed_at'] == null) {
      final remaining = DateTime.parse(match['voting_closes_at'])
          .difference(DateTime.now());
      if (remaining > Duration.zero) {
        _deadline = Timer(remaining + const Duration(seconds: 1), refresh);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(MatchVoting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_contentSignature(oldWidget.match, oldWidget.roster) !=
        _contentSignature(widget.match, widget.roster)) {
      _reload();
    }
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: _summary,
    builder: (context, snapshot) => _VoteScope(
      source: this,
      result: _summary == null ? null : snapshot,
      child: widget.child,
    ),
  );
}

class _VoteScope extends InheritedWidget {
  const _VoteScope({
    required this.source,
    required this.result,
    required super.child,
  });
  final _MatchVotingState source;
  final AsyncSnapshot<Json>? result;

  // A tab can also be opened on its own, without the match page.
  static Widget watch(
    BuildContext context,
    Json match,
    List<Json> roster,
    Widget Function(_VoteScope) builder,
  ) {
    final scope = context.dependOnInheritedWidgetOfExactType<_VoteScope>();
    if (scope != null) return builder(scope);
    return MatchVoting(
      match: match,
      roster: roster,
      child: Builder(
        builder: (context) =>
            builder(context.dependOnInheritedWidgetOfExactType<_VoteScope>()!),
      ),
    );
  }

  @override
  bool updateShouldNotify(_VoteScope oldWidget) => oldWidget.result != result;
}

class _PostGameTabState extends State<PostGameTab> {
  final _capture = GlobalKey();
  Json get match => widget.match;
  bool get complete => match['status'] == 'completed';
  bool get editable => context.club.isAdmin && match['status'] != 'cancelled';
  bool get voting => context.club.enabled('voting');
  bool get assists => context.club.enabled('assists');
  List<Json> get lineup =>
      widget.roster.where((r) => r['status'] == 'main').toList();
  Json get params => {'p_match_id': match['id']};
  late _MatchVotingState _votes;

  // A scored goal or attendance change has already committed. Never ask
  // the user to repeat it if only the activity log or recalculation fails.
  Future<void> _afterWrite(Json fixture, {Json? activity}) async {
    String? warning;
    if (activity != null) {
      try {
        await db.from('match_activity_log').insert(activity);
      } catch (_) {
        warning = 'Kaydedildi, ancak hareket geçmişi güncellenemedi.';
      }
    }
    if (fixture['voting_revealed_at'] != null) {
      try {
        await db.rpc(
          'rpc_finalize_match_voting',
          params: {'p_match_id': fixture['id']},
        );
      } catch (_) {
        warning = 'Kaydedildi, ancak maç puanları güncellenemedi. Yeniden hesaplamayı dene.';
      }
    }
    if (mounted) {
      if (warning != null) toast(context, warning);
      widget.refresh();
      _votes.refresh();
    }
  }

  Future<void> _applyScore(
    Json fixture,
    _Score input, {
    bool checkConcurrency = true,
  }) async {
    if (checkConcurrency &&
        fixture['updated_at'] != widget.match['updated_at']) {
      throw const FormatException(
        'Maç bilgileri değişti. Skoru kontrol edip yeniden dene.',
      );
    }
    final isCompleted = fixture['status'] == 'completed';
    if (input.finish || isCompleted) {
      await db.rpc(
        'rpc_complete_match',
        params: {
          'p_match_id': fixture['id'],
          'p_score_a': input.a,
          'p_score_b': input.b,
          'p_expected_updated_at': checkConcurrency
              ? fixture['updated_at']
              : null,
        },
      );
      await _afterWrite(fixture);
      return;
    }
    final club = context.clubRead;
    final score = {'score_a': input.a, 'score_b': input.b};
    final activity = <String, dynamic>{
      'match_id': fixture['id'],
      'group_id': fixture['group_id'],
      'actor_member_id': club.memberId,
      'event_type': 'score_updated',
      'message_tr':
          "Skor güncellendi: ${_team(fixture, 'A')} ${input.a} - ${input.b} ${_team(fixture, 'B')}.",
      'metadata': score,
    };
    await db
        .from('matches')
        .update(score)
        .eq('group_id', fixture['group_id'])
        .eq('id', fixture['id'])
        .eq('status', fixture['status'])
        .select('id')
        .single();
    await _afterWrite(fixture, activity: activity);
  }

  Future<void> _editScore(
    List<Json> goals, {
    int? initialA,
    int? initialB,
    bool checkConcurrency = true,
  }) async {
    final fixture = widget.match;
    final votingEnabled =
        context.clubRead.settings['feature_toggles']['voting'] != false;
    final input = await sheet<_Score>(
      context,
      _ScoreEditor(
        fixture,
        goals,
        votingEnabled,
        initialA: initialA,
        initialB: initialB,
      ),
    );
    if (input == null || !mounted) return;
    await _applyScore(fixture, input, checkConcurrency: checkConcurrency);
  }

  Future<void> _editTotals(List<Json> goals) async {
    final fixture = match;
    final assistsEnabled =
        context.clubRead.settings['feature_toggles']['assists'] != false;
    final result = await push<_TotalsResult>(
      context,
      _TotalsEditor(fixture, widget.roster, goals, assistsEnabled),
    );
    if (result == null || !mounted) return;
    if (result.saved) {
      await _afterWrite(fixture);
    }
    if (result.syncScore && mounted) {
      await _editScore(
        goals,
        initialA: result.scoreA,
        initialB: result.scoreB,
        checkConcurrency: !result.saved,
      );
    }
  }

  Future<void> _attendance() async {
    final fixture = widget.match;
    final changed = await openBatchAttendanceSheet(
      context,
      fixture,
      widget.roster,
    );
    if (changed && mounted) {
      await _afterWrite(fixture);
    }
  }

  Future<void> _openLiveScore(List<Json> goals) async {
    final assistsEnabled =
        context.clubRead.settings['feature_toggles']['assists'] != false;
    final changed = await push<bool>(
      context,
      LiveScorePage(
        match: match,
        roster: widget.roster,
        initialGoals: goals,
        assistsEnabled: assistsEnabled,
      ),
    );
    if (changed == true && mounted) {
      widget.refresh();
      _votes.refresh();
    }
  }

  Future<void> _vote(List<Json> goals) async {
    final me = context.clubRead.memberId;
    final changed = await openMatchBallot(
      context,
      match,
      me,
      assistsEnabled: context.clubRead.enabled('assists'),
      lineup: lineup,
      goals: goals,
    );
    if (changed && mounted) {
      _votes.refresh();
      widget.refresh();
    }
  }

  Future<void> _finalize({bool early = false}) async {
    if (early &&
        !await confirm(
          context,
          'Oylama şimdi kapatılsın mı?',
          'Oy kullanmamış oyuncular artık oy veremeyecek.',
          label: 'Sonuçları açıkla',
        )) {
      return;
    }
    if (!mounted) return;
    await db.rpc('rpc_finalize_match_voting', params: params);
    if (mounted) {
      _votes.refresh();
      widget.refresh();
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (match['status'] == 'cancelled') {
      return const EmptyView(
        'Maç iptal edildi',
        detail: 'Bu maç için skor ve oylama kapalı.',
      );
    }
    return _VoteScope.watch(context, match, widget.roster, (votes) {
      _votes = votes.source;
      final result = votes.result;
      if (result == null) return _content(null);
      if (result.connectionState != ConnectionState.done) {
        return const LoadingView();
      }
      if (result.hasError) return LoadError(_votes.refresh);
      return _content(result.requireData);
    });
  }

  Widget _content(Json? summary) {
    final c = context.c;
    final goals = widget.goals;
    final players = (summary?['players'] as List? ?? []).cast<Json>();
    final mvp = players.where((p) => p['is_mvp'] == true).firstOrNull;
    final scoreA = match['score_a'];
    final scoreB = match['score_b'];
    final scoreDisplay = "${scoreA ?? '–'} – ${scoreB ?? '–'}";
    final scorePlain = "${scoreA ?? '–'} - ${scoreB ?? '–'}";
    final names = {
      for (final row in widget.roster) row['member_id']: _name(row),
    };
    final totals = _tallies(goals);
    final hasGoals = totals.values.any((t) => t.goals > 0 || t.assists > 0);
    final voters = summary?['voters_count'] ?? 0;
    final eligible = summary?['eligible_voters_count'] ?? 0;
    final canVote =
        voting &&
        lineup.any((r) => _rateable(r, context.club.memberId)) &&
        lineup.any((r) => r['member_id'] == context.club.memberId);
    final reveal = summary?['is_revealed'] == true;
    final closing = summary?['voting_closes_at'];
    final venue = _venueName(match);
    final date = _matchDateLabel(match);
    final cardFooter = [
      'Abonman',
      ?venue,
      if (complete) 'Maç sonucu',
    ].join(' · ');

    final shareLines = [
      match['title'],
      [if (date.isNotEmpty) date, ?venue].join(' · '),
      "${_team(match, 'A')} $scorePlain ${_team(match, 'B')}",
      if (mvp != null) "Maçın oyuncusu: ${mvp['display_name']}",
      if (totals.values.any((t) => t.goals > 0))
        "Goller: ${[for (final e in totals.entries)
          if (e.value.goals > 0) "${names[e.key.id] ?? 'Oyuncu'}${e.value.goals > 1 ? ' × ${e.value.goals}' : ''}"].join(', ')}",
    ].where((line) => line.toString().trim().isNotEmpty).join('\n');

    return RefreshIndicator(
      onRefresh: () async {
        final previous = _votes._summary;
        await widget.refresh();
        if (!mounted || _votes._summary == null) return;
        if (_votes._summary == previous) _votes.refresh();
        // FutureBuilder owns the error and provides the retry action.
        await _votes._summary?.then<void>((_) {}, onError: (Object _) {});
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _pad,
        child: _constrainWidth(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MatchCard(
                match,
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                  child: Column(
                    children: [
                      const Divider(),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _TeamPill('A', match),
                            ),
                          ),
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(scoreDisplay, style: board(44)),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _TeamPill('B', match),
                            ),
                          ),
                        ],
                      ),
                      if (mvp != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: c.tint(c.warning),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: c.warning.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              PersonAvatar(
                                mvp['display_name'],
                                url: mvp['avatar_url'],
                                size: 38,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      mvp['display_name'],
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      [
                                        'Maçın oyuncusu',
                                        if (mvp['avg_rating'] != null)
                                          '${_number(mvp['avg_rating'] as num)} / 10',
                                      ].join(' · '),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: c.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(LucideIcons.trophy, color: c.warning),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                _capture,
                footer: cardFooter,
              ),
              _gap,
              if (complete) ...[
                _ShareCard(
                  _capture,
                  shareLines,
                  match['id'],
                  filename: 'abonman-skor.png',
                ),
                if (editable) ...[
                  _gap,
                  ActionButton(
                    'Skoru düzenle',
                    icon: LucideIcons.pencil,
                    secondary: true,
                    onPressed: () => _editScore(goals),
                  ),
                ],
              ] else if (editable) ...[
                if (const [
                  'open',
                  'teams_ready',
                  'locked',
                  'started',
                ].contains(match['status'])) ...[
                  ActionButton(
                    'Canlı skor tut',
                    icon: LucideIcons.radio,
                    secondary: true,
                    onPressed: () => _openLiveScore(goals),
                  ),
                  _gap,
                ],
                _GuidedFinishCard(
                  assists: assists,
                  voting: voting,
                  hasGoals: hasGoals,
                  canEditTotals: lineup.isNotEmpty || totals.isNotEmpty,
                  onEditTotals: () => _editTotals(goals),
                  onEditScore: () => _editScore(goals),
                ),
              ],
              if (complete && summary != null) ...[
                _section,
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(
                      reveal ? 'Oyuncu sıralaması' : 'Maç oylaması',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '$voters / $eligible yanıt',
                      style: TextStyle(color: c.secondary),
                    ),
                  ],
                ),
                _gap,
                if (reveal) ...[
                  if (players.isNotEmpty)
                    _Results(
                      players,
                      summary['weights'] ??
                          context.club.settings['mvp_weights'],
                    )
                  else
                    const Text('Bu maç için puan verilmedi.'),
                  if (editable) ...[
                    _gap,
                    ActionButton(
                      'Puanları yeniden hesapla',
                      secondary: true,
                      onPressed: () => _finalize(),
                    ),
                  ],
                ] else ...[
                  if (closing != null)
                    Text(
                      "Son oy zamanı ${DateFormat('d MMMM HH:mm', 'tr_TR').format(turkeyTime(DateTime.parse(closing)))}.",
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    canVote
                        ? 'Oylar gizli. Herkes yanıtladığında veya süre dolduğunda sonuçlar açıklanır.'
                        : voting
                        ? 'Yalnızca maçta oynayanlar oy verebilir.'
                        : 'Grup yöneticisi oylamayı kapattı.',
                    style: TextStyle(color: c.secondary),
                  ),
                  if (canVote) ...[
                    _gap,
                    ActionButton(
                      summary['has_caller_voted'] == true
                          ? 'Oylarımı düzenle'
                          : 'Oyuncuları puanla',
                      icon: LucideIcons.award,
                      onPressed: () => _vote(goals),
                    ),
                  ],
                  if (editable)
                    TextButton(
                      onPressed: () => _run(() => _finalize(early: true)),
                      child: const Text('Oylamayı erken kapat'),
                    ),
                ],
              ] else if (!complete && voting) ...[
                _gap,
                Text(
                  'Maç tamamlandığında oyuncu oylaması açılacak.',
                  style: TextStyle(color: c.secondary),
                ),
              ],
              if (context.club.enabled('minigames')) ...[
                _section,
                _MatchPredictionsCard(match: match, roster: widget.roster),
              ],
              if (goals.any((g) => g['minute'] != null)) ...[
                _section,
                _GoalTimelineStrip(
                  match: match,
                  goals: goals,
                  names: names,
                  assistsEnabled: assists,
                ),
              ],
              _section,
              SectionTitle(assists ? 'Goller ve asistler' : 'Goller'),
              _gap,
              if (totals.isEmpty && !editable)
                Text(
                  'Henüz gol kaydı yok.',
                  style: TextStyle(color: c.secondary),
                ),
              for (final side in _sides)
                if (totals.entries.any(
                  (e) => e.key.side == side && (e.value.goals > 0 || assists),
                )) ...[
                  _TeamName(side, match),
                  for (final entry in totals.entries)
                    if (entry.key.side == side &&
                        (entry.value.goals > 0 || assists))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(names[entry.key.id] ?? 'Oyuncu'),
                        subtitle: Text(
                          _contributions(entry.value, assists: assists),
                          style: TextStyle(
                            color: c.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  _gap,
                ],
              if (editable) ...[
                if (complete)
                  ActionButton(
                    assists
                        ? 'Golleri ve asistleri düzenle'
                        : 'Golleri düzenle',
                    secondary: true,
                    icon: LucideIcons.pencil,
                    onPressed: lineup.isEmpty && totals.isEmpty
                        ? null
                        : () => _editTotals(goals),
                  ),
                if (lineup.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Gol eklemek için önce kadroya oyuncu ekle.',
                      style: TextStyle(color: c.secondary),
                    ),
                  ),
                if (widget.roster.any(
                  (r) => r['status'] == 'main' || r['status'] == 'no_show',
                )) ...[
                  _section,
                  ActionButton(
                    'Katılımı düzenle',
                    secondary: true,
                    icon: LucideIcons.users,
                    onPressed: _attendance,
                  ),
                  for (final r in widget.roster.where(
                    (r) => r['status'] == 'no_show',
                  ))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_name(r)),
                      trailing: Text(
                        'Gelmedi',
                        style: TextStyle(
                          color: c.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ],
              if (complete && reveal && context.club.enabled('minigames')) ...[
                _section,
                MatchMissionsRevealCard(
                  matchId: match['id'],
                  groupId: context.club.id,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GuidedFinishCard extends StatelessWidget {
  const _GuidedFinishCard({
    required this.assists,
    required this.voting,
    required this.hasGoals,
    required this.canEditTotals,
    required this.onEditTotals,
    required this.onEditScore,
  });

  final bool assists;
  final bool voting;
  final bool hasGoals;
  final bool canEditTotals;
  final Future<void> Function() onEditTotals;
  final Future<void> Function() onEditScore;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget stepBadge(int step, bool done) => Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? c.tint(c.success) : c.field,
        border: Border.all(
          color: done ? c.success.withValues(alpha: 0.5) : c.strong,
        ),
      ),
      child: Center(
        child: done
            ? Icon(LucideIcons.check, size: 14, color: c.success)
            : Text('$step', style: board(14, color: c.ink)),
      ),
    );

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              stepBadge(1, hasGoals),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      assists ? 'Golleri ve asistleri gir' : 'Golleri gir',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      hasGoals
                          ? 'Kayıtlar eklendi. İstersen güncelleyip skora eşitleyebilirsin.'
                          : 'Önce oyuncu istatistiklerini gir, sonra tek dokunuşla skoru eşitle.',
                      style: TextStyle(fontSize: 13, color: c.secondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ActionButton(
            assists ? 'Golleri ve asistleri düzenle' : 'Golleri düzenle',
            icon: LucideIcons.pencil,
            secondary: hasGoals,
            onPressed: canEditTotals ? onEditTotals : null,
          ),
          const Divider(height: 24),
          Row(
            children: [
              stepBadge(2, false),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      voting
                          ? 'Skoru onayla ve oylamayı aç'
                          : 'Resmi skoru onayla',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      voting
                          ? 'Maç tamamlandığında kadro kapanır ve oyuncu oylaması başlar.'
                          : 'Maç tamamlandığında kadro kapanır ve resmi skor yayınlanır.',
                      style: TextStyle(fontSize: 13, color: c.secondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ActionButton(
            'Skoru gir',
            icon: LucideIcons.check,
            secondary: !hasGoals && canEditTotals,
            onPressed: onEditScore,
          ),
        ],
      ),
    );
  }
}

class _BatchAttendanceSheet extends StatefulWidget {
  const _BatchAttendanceSheet({required this.match, required this.rows});
  final Json match;
  final List<Json> rows;

  @override
  State<_BatchAttendanceSheet> createState() => _BatchAttendanceSheetState();
}

class _BatchAttendanceSheetState extends State<_BatchAttendanceSheet> {
  late final Map<String, String> _initial = {
    for (final r in widget.rows)
      r['member_id'] as String: r['status'] as String,
  };
  late final Map<String, String> _draft = {..._initial};
  bool _saving = false;

  List<MapEntry<String, String>> get _pending => [
    for (final entry in _draft.entries)
      if (_initial[entry.key] != entry.value) entry,
  ];

  Future<void> _save() async {
    final changes = _pending;
    if (changes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    // Apply no_show first so freed slots are available before restoring any
    // no_show -> main players against capacity triggers.
    changes.sort((a, b) {
      if (a.value == b.value) return 0;
      return a.value == 'no_show' ? -1 : 1;
    });
    setState(() => _saving = true);
    int applied = 0;
    Object? firstError;
    try {
      for (final entry in changes) {
        try {
          await db.rpc(
            'rpc_set_match_attendance',
            params: {
              'p_match_id': widget.match['id'],
              'p_member_id': entry.key,
              'p_status': entry.value,
            },
          );
          applied++;
        } catch (e) {
          firstError ??= e;
        }
      }
      if (!mounted) return;
      if (firstError != null) {
        toast(
          context,
          applied > 0
              ? '$applied oyuncu güncellendi, ancak bir değişiklik kaydedilemedi: ${errorText(firstError)}'
              : errorText(firstError),
        );
      }
      Navigator.pop(context, applied > 0);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final pendingCount = _pending.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Katılımı düzenle'),
        const SizedBox(height: 4),
        Text(
          'Maça gelmeyen oyuncuları kapat, sonra tek seferde kaydet. Varsa gol kayıtlarını ayrıca kontrol et.',
          style: TextStyle(fontSize: 14, color: c.secondary),
        ),
        _gap,
        AbsorbPointer(
          absorbing: _saving,
          child: Column(
            children: [
              for (final row in widget.rows)
                Builder(
                  builder: (context) {
                    final memberId = row['member_id'] as String;
                    final played = _draft[memberId] == 'main';
                    final modified = _draft[memberId] != _initial[memberId];
                    return SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: played,
                      onChanged: (value) {
                        unawaited(HapticFeedback.selectionClick());
                        setState(
                          () => _draft[memberId] = value ? 'main' : 'no_show',
                        );
                      },
                      title: Text(
                        _name(row),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        played
                            ? (modified ? 'Oynadı (değişti)' : 'Oynadı')
                            : (modified ? 'Gelmedi (değişti)' : 'Gelmedi'),
                        style: TextStyle(
                          color: played
                              ? (modified ? c.accent : c.secondary)
                              : c.danger,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        _gap,
        ActionButton(
          pendingCount > 0
              ? 'Değişiklikleri kaydet ($pendingCount)'
              : 'Değişiklikleri kaydet',
          icon: LucideIcons.check,
          loading: _saving,
          onPressed: pendingCount > 0 && !_saving ? _save : null,
        ),
      ],
    );
  }
}

typedef _Score = ({int a, int b, bool finish});

class _ScoreEditor extends StatefulWidget {
  const _ScoreEditor(
    this.match,
    this.goals,
    this.voting, {
    this.initialA,
    this.initialB,
  });
  final Json match;
  final List<Json> goals;
  final bool voting;
  final int? initialA;
  final int? initialB;
  @override
  State<_ScoreEditor> createState() => _ScoreEditorState();
}

class _ScoreEditorState extends State<_ScoreEditor> {
  late final counts = {
    for (final s in _sides)
      s: widget.goals
          .where((g) => g['team'] == s && g['scorer_member_id'] != null)
          .length
          .clamp(0, 99),
  };
  late final scores = <String, int>{
    'A': widget.initialA ?? widget.match['score_a'] ?? counts['A']!,
    'B': widget.initialB ?? widget.match['score_b'] ?? counts['B']!,
  };
  Future<void> _submit(bool finish) async {
    final score = (a: scores['A']!, b: scores['B']!, finish: finish);
    if (finish &&
        !await confirm(
          context,
          'Maç tamamlansın mı?',
          widget.voting
              ? 'Kadro kapanacak ve oylama başlayacak.'
              : 'Kadro kapanacak ve skor kaydedilecek.',
          label: 'Maçı tamamla',
        )) {
      return;
    }
    if (mounted) Navigator.pop(context, score);
  }

  @override
  Widget build(BuildContext context) {
    final done = widget.match['status'] == 'completed';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SectionTitle('Maç skoru'),
        _gap,
        for (final side in _sides)
          Row(
            children: [
              Expanded(child: _TeamName(side, widget.match)),
              IconButton(
                tooltip: 'Gol azalt',
                onPressed: scores[side]! > 0
                    ? () => setState(() => scores[side] = scores[side]! - 1)
                    : null,
                icon: const Icon(LucideIcons.minus),
              ),
              SizedBox(
                width: 48,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${scores[side]}', style: board(34)),
                ),
              ),
              IconButton(
                tooltip: 'Gol artır',
                onPressed: scores[side]! < 99
                    ? () => setState(() => scores[side] = scores[side]! + 1)
                    : null,
                icon: const Icon(LucideIcons.plus),
              ),
            ],
          ),
        if (widget.goals.isNotEmpty &&
            _sides.any((s) => counts[s] != scores[s]))
          TextButton(
            onPressed: () => setState(() => scores.addAll(counts)),
            child: Text("Gollere eşitle (${counts['A']} - ${counts['B']})"),
          ),
        _gap,
        ActionButton(
          'Skoru kaydet',
          secondary: !done,
          onPressed: () => _submit(false),
        ),
        if (!done) ...[
          _gap,
          ActionButton(
            widget.voting ? 'Maçı bitir ve oylamayı aç' : 'Maçı bitir',
            onPressed: () => _submit(true),
          ),
        ],
      ],
    );
  }
}
