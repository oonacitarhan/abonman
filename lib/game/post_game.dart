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
          .select()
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
        .eq('id', match['id'])
        .eq('status', match['status'])
        .select('id')
        .single();
    await _afterWrite(match, activity: activity);
  }

  Future<void> _addGoal() async {
    final match = widget.match;
    final result = await sheet<Json>(
      context,
      _GoalEditor(match, lineup, assists),
    );
    if (result == null || !mounted) return;
    await db.from('match_goals').insert({
      'group_id': match['group_id'],
      'match_id': match['id'],
      ...result,
    });
    await _afterWrite(match);
  }

  Future<void> _removeGoal(Json goal, String name) async {
    final match = widget.match;
    if (!await confirm(
      context,
      'Gol silinsin mi?',
      '$name için bu gol ve varsa asist kaydı silinecek. Maç skoru değişmeyecek.',
      label: 'Sil',
      danger: true,
    )) {
      return;
    }
    await db
        .from('match_goals')
        .delete()
        .eq('match_id', match['id'])
        .eq('id', goal['id'])
        .select('id')
        .single();
    await _afterWrite(match);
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
    final saved = await db
        .from('match_ratings')
        .select('target_member_id, attributes, is_mvp_vote')
        .eq('match_id', match['id'])
        .eq('voter_member_id', me);
    if (!mounted) return;
    final targets = lineup.where((p) => p['member_id'] != me).toList();
    if (targets.isEmpty) return;
    final changed = await push<bool>(context, _Ballot(match, targets, saved));
    if (changed == true && mounted) {
      toast(context, 'Oyların kaydedildi.');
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
    final voters = summary?['voters_count'] ?? 0;
    final eligible = summary?['eligible_voters_count'] ?? 0;
    final canVote =
        voting &&
        lineup.length >= 2 &&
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
                  if (goals.isNotEmpty)
                    "Goller: ${goals.map((g) => names[g['scorer_member_id']] ?? 'Oyuncu').join(', ')}",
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
                  '$voters / $eligible oy',
                  style: TextStyle(color: context.c.secondary),
                ),
              ),
              _gap,
              if (reveal) ...[
                if (players.isNotEmpty)
                  _Results(
                    players,
                    summary['weights'] ?? context.club.settings['mvp_weights'],
                  ),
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
                      ? 'Oylar gizli. Herkes oy verdiğinde veya süre dolduğunda sonuçlar açıklanır.'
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
            if (goals.isEmpty)
              Text(
                'Henüz gol kaydı yok.',
                style: TextStyle(color: context.c.secondary),
              )
            else
              Panel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final goal in goals)
                      ListTile(
                        leading: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: _color(
                              match['team_${goal['team'].toString().toLowerCase()}_color'],
                            ),
                            shape: BoxShape.circle,
                            border: Border.all(color: context.c.strong),
                          ),
                        ),
                        title: Text(
                          names[goal['scorer_member_id']] ?? 'Oyuncu',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [
                            _team(match, goal['team']),
                            if (assists && goal['assist_member_id'] != null)
                              "Asist: ${names[goal['assist_member_id']] ?? 'Oyuncu'}",
                          ].join(' · '),
                        ),
                        trailing: editable
                            ? IconButton(
                                tooltip: 'Golü sil',
                                icon: const Icon(LucideIcons.trash2, size: 18),
                                onPressed: () => _run(
                                  () => _removeGoal(
                                    goal,
                                    names[goal['scorer_member_id']] ?? 'Oyuncu',
                                  ),
                                ),
                              )
                            : null,
                      ),
                  ],
                ),
              ),
            if (editable) ...[
              _gap,
              ActionButton(
                'Gol ekle',
                secondary: true,
                icon: LucideIcons.plus,
                onPressed: lineup.isEmpty ? null : _addGoal,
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
      s: widget.goals.where((g) => g['team'] == s).length.clamp(0, 99),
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

class _GoalEditor extends StatefulWidget {
  const _GoalEditor(this.match, this.lineup, this.assists);
  final Json match;
  final List<Json> lineup;
  final bool assists;
  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  String side = 'A';
  String? scorer, assist;
  @override
  Widget build(BuildContext context) {
    final roster = [
      ...widget.lineup.where((p) => p['team'] == side),
      ...widget.lineup.where((p) => p['team'] != side),
    ];
    Widget field(bool goal) => DropdownButtonFormField<String>(
      key: ValueKey((side, goal, goal ? null : scorer)),
      initialValue: goal ? scorer : assist,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: goal ? 'Golü atan' : 'Asist yapan',
      ),
      items: [
        if (!goal)
          const DropdownMenuItem(value: null, child: Text('Asist yok')),
        for (final row in roster)
          if (goal || row['member_id'] != scorer)
            DropdownMenuItem(
              value: row['member_id'] as String,
              child: Text(
                [
                  _name(row),
                  if (row['team'] != null) _team(widget.match, row['team']),
                ].join(' · '),
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
      onChanged: (value) => setState(() {
        if (goal) {
          scorer = value;
          if (assist == value) assist = null;
        } else {
          assist = value;
        }
      }),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SectionTitle('Gol ekle'),
        _gap,
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            selected: {side},
            segments: [
              for (final s in _sides)
                ButtonSegment(value: s, label: _TeamName(s, widget.match)),
            ],
            onSelectionChanged: (value) => setState(() {
              side = value.first;
              scorer = null;
              assist = null;
            }),
          ),
        ),
        _gap,
        field(true),
        if (widget.assists) ...[_gap, field(false)],
        _gap,
        Text(
          'Bu kayıt skoru değiştirmez. Skor ekranında gollere eşitleyebilirsin.',
          style: TextStyle(color: context.c.secondary),
        ),
        _gap,
        ActionButton(
          'Golü kaydet',
          onPressed: scorer == null
              ? null
              : () async => Navigator.pop(context, <String, dynamic>{
                  'team': side,
                  'scorer_member_id': scorer,
                  'assist_member_id': assist,
                }),
        ),
      ],
    );
  }
}
