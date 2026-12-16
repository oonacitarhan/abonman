part of 'game.dart';

class PostGameTab extends StatefulWidget {
  const PostGameTab({
    super.key,
    required this.match,
    required this.roster,
    required this.refresh,
  });
  final Json match;
  final List<Json> roster;
  final VoidCallback refresh;
  @override
  State<PostGameTab> createState() => _PostGameTabState();
}

typedef _Report = ({List<Json> goals, Json? summary});

class _PostGameTabState extends State<PostGameTab> {
  final _capture = GlobalKey();
  late Future<_Report> _data;
  Timer? _deadline;
  Json get match => widget.match;
  bool get complete => match['status'] == 'completed';
  bool get editable => context.club.isAdmin && match['status'] != 'cancelled';
  bool get voting => context.club.settings['feature_toggles']['voting'];
  bool get assists => context.club.settings['feature_toggles']['assists'];
  List<Json> get lineup =>
      widget.roster.where((r) => r['status'] == 'main').toList();
  Json get params => {'p_match_id': match['id']};

  Future<_Report> _fetch() async {
    final (goals, summary) = await (
      db
          .from('match_goals')
          .select('team,scorer_member_id,assist_member_id')
          .eq('group_id', match['group_id'])
          .eq('match_id', match['id'])
          .order('created_at', ascending: true),
      complete &&
              (match['voting_closes_at'] != null ||
                  match['voting_revealed_at'] != null)
          ? db.rpc<Json>('rpc_get_match_voting_summary', params: params)
          : Future<Json?>.value(null),
    ).wait;
    return (goals: goals, summary: summary);
  }

  void _reload() {
    _data = _fetch();
    _deadline?.cancel();
    if (complete &&
        match['voting_closes_at'] != null &&
        match['voting_revealed_at'] == null) {
      final remaining = DateTime.parse(match['voting_closes_at'])
          .difference(DateTime.now());
      if (remaining > Duration.zero) {
        _deadline = Timer(
          remaining + const Duration(seconds: 1),
          () => setState(_reload),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(PostGameTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.match != match || oldWidget.roster != widget.roster) {
      _reload();
    }
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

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
      setState(_reload);
    }
  }

  Future<void> _editScore(List<Json> goals) async {
    final match = widget.match;
    final input = await sheet<_Score>(
      context,
      _ScoreEditor(match, goals, voting),
    );
    if (input == null || !mounted) return;
    if (match['updated_at'] != widget.match['updated_at']) {
      throw const FormatException(
        'Maç bilgileri değişti. Skoru kontrol edip yeniden dene.',
      );
    }
    final club = context.club;
    final closes = DateTime.now().toUtc().add(
      Duration(hours: (club.settings['voting_reveal_hours'] as num).toInt()),
    );
    final score = {'score_a': input.a, 'score_b': input.b};
    final activity = <String, dynamic>{
      'match_id': match['id'],
      'group_id': match['group_id'],
      'actor_member_id': club.memberId,
      'event_type': input.finish ? 'match_completed' : 'score_updated',
      'message_tr':
          "${input.finish ? 'Maç tamamlandı' : 'Skor güncellendi'}: ${_team(match, 'A')} ${input.a} - ${input.b} ${_team(match, 'B')}.",
      'metadata': score,
    };
    await db
        .from('matches')
        .update({
          ...score,
          if (input.finish) ...{
            'status': 'completed',
            'voting_closes_at': voting ? closes.toIso8601String() : null,
          },
        })
        .eq('group_id', match['group_id'])
        .eq('id', match['id'])
        .eq('status', match['status'])
        .select('id')
        .single();
    await _afterWrite(match, activity: activity);
  }

  Future<void> _editTotals(List<Json> goals) async {
    final fixture = match;
    final changed = await push<bool>(
      context,
      _TotalsEditor(fixture, widget.roster, goals, assists),
    );
    if (changed == true && mounted) await _afterWrite(fixture);
  }

  Future<void> _attendance() async {
    final match = widget.match;
    final row = await sheet<Json>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SectionTitle('Katılımı düzenle'),
          _gap,
          for (final row in widget.roster.where(
            (r) => r['status'] == 'main' || r['status'] == 'no_show',
          ))
            ListTile(
              onTap: () => Navigator.pop(context, row),
              title: Text(_name(row)),
              trailing: Text(
                row['status'] == 'main' ? 'Oynadı' : 'Gelmedi',
                style: TextStyle(
                  color: row['status'] == 'main'
                      ? context.c.secondary
                      : context.c.danger,
                ),
              ),
            ),
        ],
      ),
    );
    if (row == null || !mounted) return;
    final absent = row['status'] == 'main';
    final next = absent ? 'no_show' : 'main';
    final text = absent
        ? 'gelmedi olarak işaretlendi'
        : 'tekrar kadroya alındı';
    final actor = context.club.memberId;
    if (!await confirm(
      context,
      absent ? '${_name(row)} gelmedi mi?' : '${_name(row)} oynadı mı?',
      'Katılım ve oylama bilgileri güncellenecek. Varsa gol kayıtlarını ayrıca kontrol et.',
      label: absent ? 'Gelmedi' : 'Oynadı',
    )) {
      return;
    }
    await db
        .from('match_registrations')
        .update({'status': next})
        .eq('group_id', match['group_id'])
        .eq('id', row['id'])
        .eq('match_id', match['id'])
        .eq('member_id', row['member_id'])
        .eq('status', row['status'])
        .select('id')
        .single();
    await _afterWrite(
      match,
      activity: {
        'match_id': match['id'],
        'group_id': match['group_id'],
        'actor_member_id': actor,
        'target_member_id': row['member_id'],
        'event_type': absent ? 'player_no_show' : 'player_restored',
        'message_tr': '${_name(row)} $text.',
        'metadata': {'status': next},
      },
    );
  }

  Future<void> _vote() async {
    final me = context.club.memberId;
    final changed = await openMatchBallot(context, match, me, lineup: lineup);
    if (changed && mounted) {
      setState(_reload);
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
      setState(_reload);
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
    return FutureBuilder<_Report>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return LoadError(() => setState(_reload));
        if (!snapshot.hasData) return const LoadingView();
        return _content(snapshot.requireData);
      },
    );
  }

  Widget _content(_Report report) {
    final goals = report.goals, summary = report.summary;
    final players = (summary?['players'] as List? ?? []).cast<Json>();
    final mvp = players.where((p) => p['is_mvp'] == true).firstOrNull;
    final score = "${match['score_a'] ?? '–'}  :  ${match['score_b'] ?? '–'}";
    final names = {
      for (final row in widget.roster) row['member_id']: _name(row),
    };
    final totals = _tallies(goals);
    final voters = summary?['voters_count'] ?? 0;
    final eligible = summary?['eligible_voters_count'] ?? 0;
    final canVote =
        voting &&
        lineup.any((r) => _rateable(r, context.club.memberId)) &&
        lineup.any((r) => r['member_id'] == context.club.memberId);
    final reveal = summary?['is_revealed'] == true;
    final closing = summary?['voting_closes_at'];
    return RefreshIndicator(
      onRefresh: () async {
        widget.refresh();
        setState(_reload);
        // FutureBuilder owns the error and provides the retry action.
        await _data.then<void>((_) {}, onError: (Object _) {});
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MatchCard(
              match,
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
                child: Column(
                  children: [
                    const Divider(),
                    Row(
                      children: [
                        Expanded(child: _TeamName('A', match)),
                        Flexible(
                          flex: 1,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(score, style: board(48)),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _TeamName('B', match),
                          ),
                        ),
                      ],
                    ),
                    if (mvp != null) ...[
                      const Divider(height: 28),
                      Row(
                        children: [
                          PersonAvatar(
                            mvp['display_name'],
                            url: mvp['avatar_url'],
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  mvp['display_name'],
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'Maçın oyuncusu',
                                  style: TextStyle(color: context.c.secondary),
                                ),
                              ],
                            ),
                          ),
                          Icon(LucideIcons.trophy, color: context.c.warning),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              _capture,
            ),
            _gap,
            if (complete)
              _ShareCard(
                _capture,
                [
                  match['title'],
                  "${_team(match, 'A')} $score ${_team(match, 'B')}",
                  if (mvp != null) "Maçın oyuncusu: ${mvp['display_name']}",
                  if (totals.values.any((t) => t.goals > 0))
                    "Goller: ${[for (final e in totals.entries)
                      if (e.value.goals > 0) "${names[e.key.id] ?? 'Oyuncu'}${e.value.goals > 1 ? ' × ${e.value.goals}' : ''}"].join(', ')}",
                ].join('\n'),
                match['id'],
              ),
            if (editable) ...[
              if (complete) _gap,
              ActionButton(
                complete ? 'Skoru düzenle' : 'Skoru gir',
                icon: LucideIcons.pencil,
                secondary: complete,
                onPressed: () => _editScore(goals),
              ),
            ],
            if (complete && summary != null) ...[
              _section,
              SectionTitle(
                reveal ? 'Maç puanları' : 'Maç oylaması',
                trailing: Text(
                  '$voters / $eligible yanıt',
                  style: TextStyle(color: context.c.secondary),
                ),
              ),
              _gap,
              if (reveal) ...[
                if (players.isNotEmpty)
                  _Results(
                    players,
                    summary['weights'] ?? context.club.settings['mvp_weights'],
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
                  style: TextStyle(color: context.c.secondary),
                ),
                if (canVote) ...[
                  _gap,
                  ActionButton(
                    summary['has_caller_voted'] == true
                        ? 'Oylarımı düzenle'
                        : 'Oyuncuları puanla',
                    icon: LucideIcons.star,
                    onPressed: _vote,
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
                style: TextStyle(color: context.c.secondary),
              ),
            ],
            _section,
            SectionTitle(assists ? 'Goller ve asistler' : 'Goller'),
            _gap,
            if (totals.isEmpty && !editable)
              Text(
                'Henüz gol kaydı yok.',
                style: TextStyle(color: context.c.secondary),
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
                      trailing: Text(
                        [
                          if (entry.value.goals > 0) '${entry.value.goals} gol',
                          if (assists && entry.value.assists > 0)
                            '${entry.value.assists} asist',
                        ].join('  ·  '),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                _gap,
              ],
            if (editable) ...[
              ActionButton(
                assists ? 'Golleri ve asistleri düzenle' : 'Golleri düzenle',
                secondary: true,
                icon: LucideIcons.pencil,
                onPressed: lineup.isEmpty && totals.isEmpty
                    ? null
                    : () => _editTotals(goals),
              ),
              if (lineup.isEmpty)
                const Text('Gol eklemek için önce kadroya oyuncu ekle.'),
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
                    title: Text(_name(r)),
                    trailing: Text(
                      'Gelmedi',
                      style: TextStyle(color: context.c.danger),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

typedef _Score = ({int a, int b, bool finish});

class _ScoreEditor extends StatefulWidget {
  const _ScoreEditor(this.match, this.goals, this.voting);
  final Json match;
  final List<Json> goals;
  final bool voting;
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
    for (final s in _sides)
      s: widget.match['score_${s.toLowerCase()}'] ?? counts[s]!,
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
