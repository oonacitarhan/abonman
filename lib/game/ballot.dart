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
  final saved = await db
      .from('match_ratings')
      .select('target_member_id,attributes,is_mvp_vote')
      .eq('group_id', match['group_id'])
      .eq('match_id', match['id'])
      .eq('voter_member_id', voter);
  if (!context.mounted) return false;
  final changed = await push<bool>(context, _Ballot(match, targets, saved));
  if (changed == true && context.mounted) {
    toast(context, 'Tercihin kaydedildi.');
  }
  return changed == true;
}

class _Ballot extends StatefulWidget {
  const _Ballot(this.match, this.players, this.saved);
  final Json match;
  final List<Json> players, saved;
  @override
  State<_Ballot> createState() => _BallotState();
}

class _BallotState extends State<_Ballot> {
  final _scores = <String, Map<String, int>>{};
  String? _mvp;
  int _index = 0;
  bool _changed = false;
  bool _submitting = false;
  List<Json> get players => widget.players;
  bool _done(Json row) => _scores[row['member_id']]!.length == skills.length;
  @override
  void initState() {
    super.initState();
    for (final row in players) {
      final id = row['member_id'];
      final saved = widget.saved
          .where((r) => r['target_member_id'] == id)
          .firstOrNull;
      final values = saved?['attributes'];
      _scores[id] = {
        for (final key in skills.keys)
          if (values?[key] is int && values[key] >= 1 && values[key] <= 5)
            key: values[key],
      };
      if (saved?['is_mvp_vote'] == true) _mvp = id;
    }
    final first = players.indexWhere((row) => !_done(row));
    _index = first < 0 ? players.length : first;
  }

  void _skip() {
    final id = players[_index]['member_id'];
    setState(() {
      if (_mvp == id) _mvp = null;
      _scores[id]!.clear();
      _changed = true;
      _index++;
    });
  }

  Future<void> _submit({bool skipAll = false}) async {
    final selected = skipAll ? <Json>[] : players.where(_done).toList();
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

  @override
  Widget build(BuildContext context) {
    final review = _index == players.length;
    final count = players.where(_done).length;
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
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$count / ${players.length} oyuncu puanlandı',
                            style: TextStyle(color: context.c.secondary),
                          ),
                        ),
                        if (!review)
                          TextButton(
                            onPressed: _submitting
                                ? null
                                : () => setState(() => _index = players.length),
                            child: const Text('Tümünü gör'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: count / players.length,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  key: ValueKey(_index),
                  padding: _pad,
                  child: review ? _review() : _rate(players[_index]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: review
                    ? ActionButton(
                        count == 0 ? 'Puan vermeden bitir' : 'Oylarımı gönder',
                        icon: LucideIcons.check,
                        onPressed: _submitting ? null : _submit,
                      )
                    : Row(
                        children: [
                          if (_index > 0)
                            IconButton(
                              tooltip: 'Önceki oyuncu',
                              icon: const Icon(LucideIcons.chevronLeft),
                              onPressed: () => setState(() => _index--),
                            ),
                          TextButton(
                            onPressed: _submitting ? null : _skip,
                            child: const Text('Atla'),
                          ),
                          Expanded(
                            child: ActionButton(
                              _index == players.length - 1
                                  ? 'Gözden geçir'
                                  : 'Sonraki oyuncu',
                              onPressed: _submitting || !_done(players[_index])
                                  ? null
                                  : () async => setState(() => _index++),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rate(Json row) {
    final id = row['member_id'] as String;
    final values = _scores[id]!;
    final member = row['group_members'] as Json?;
    final profile = member?['profiles'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            PersonAvatar(_name(row), url: profile?['avatar_url'], size: 48),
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
                    style: TextStyle(color: context.c.secondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        _section,
        Text(
          'Bu maçtaki performansına 1 ile 5 yıldız ver.',
          style: TextStyle(color: context.c.secondary),
        ),
        _gap,
        for (final skill in skills.entries) ...[
          LayoutBuilder(
            builder: (context, bounds) {
              final compact =
                  bounds.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(16) > 18;
              final scale = Row(
                children: [
                  for (int i = 1; i <= 5; i++)
                    Expanded(
                      child: Semantics(
                        label: '${skill.value} $i yıldız',
                        selected: values[skill.key] == i,
                        button: true,
                        child: InkResponse(
                          onTap: () => setState(() {
                            values[skill.key] = i;
                            _changed = true;
                          }),
                          child: SizedBox(
                            height: 50,
                            child: Icon(
                              LucideIcons.star,
                              size: 26,
                              color: i <= (values[skill.key] ?? 0)
                                  ? context.c.accent
                                  : context.c.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
              final label = Text(
                skill.value,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              );
              return compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, scale],
                    )
                  : Row(
                      children: [
                        SizedBox(width: 80, child: label),
                        Expanded(child: scale),
                      ],
                    );
            },
          ),
          const Divider(height: 10),
        ],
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
        Text(
          'Oyların gizli kalır. Yalnızca ortalamalar ve toplam oy sayısı açıklanır.',
          style: TextStyle(color: context.c.secondary),
        ),
      ],
    );
  }

  Widget _review() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'İstersen puanladığın bir oyuncuyu maçın oyuncusu seç. Puanları değiştirmek için kaleme dokun.',
        style: TextStyle(color: context.c.secondary),
      ),
      _gap,
      Panel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, p) in players.indexed)
              ListTile(
                selected: _mvp == p['member_id'],
                onTap: _submitting || !_done(p)
                    ? null
                    : () => setState(() {
                        _mvp = _mvp == p['member_id'] ? null : p['member_id'];
                        _changed = true;
                      }),
                leading: Icon(
                  _mvp == p['member_id']
                      ? LucideIcons.trophy
                      : LucideIcons.circle,
                ),
                title: Text(_name(p)),
                subtitle: _done(p)
                    ? Text(
                        '${_number(_scores[p['member_id']]!.values.reduce((a, b) => a + b) / skills.length)} / 5',
                      )
                    : const Text('Puan verilmedi'),
                trailing: IconButton(
                  tooltip: '${_name(p)} puanlarını düzenle',
                  icon: const Icon(LucideIcons.pencil, size: 18),
                  onPressed: _submitting
                      ? null
                      : () => setState(() => _index = i),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _Results extends StatelessWidget {
  const _Results(this.players, this.weights);
  final List<Json> players;
  final Json weights;
  @override
  Widget build(BuildContext context) => Panel(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final p in players)
          ListTile(
            onTap: () => _details(context, p),
            leading: PersonAvatar(
              p['display_name'],
              url: p['avatar_url'],
              size: 34,
            ),
            title: Text(
              p['display_name'],
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${_number(p['avg_rating'] / 2)} / 5  ·  ${p['mvp_votes']} MVP oyu',
            ),
            trailing: Text(
              '${_number(p['total_points'], 2)} puan',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
      ],
    ),
  );
  void _details(BuildContext context, Json p) {
    final items = [
      ('Oy ortalaması (10 üzerinden)', p['avg_rating'] as num, 'rating'),
      ('Gol', p['goals'] as num, 'goal'),
      ('Asist', p['assists'] as num, 'assist'),
      ('Galibiyet', p['won'] == true ? 1 : 0, 'win'),
      ('MVP oy oranı', p['mvp_vote_share'] as num, 'mvp_vote_share'),
    ];
    sheet<void>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SectionTitle(p['display_name']),
          _gap,
          for (final (label, value, key) in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              subtitle: Text(
                '${_number(value, 2)} × ${_number(weights[key], 2)}',
              ),
              trailing: Text(_number(value * weights[key], 2)),
            ),
          const Divider(),
          SectionTitle(
            'Toplam',
            trailing: Text('${_number(p['total_points'], 2)} puan'),
          ),
        ],
      ),
    );
  }
}
