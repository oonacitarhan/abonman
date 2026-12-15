part of 'game.dart';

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

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      await db.rpc(
        'rpc_submit_match_ratings',
        params: {
          'p_match_id': widget.match['id'],
          'p_ratings': [
            for (final row in players)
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
          title: Text(review ? 'Maçın oyuncusu' : 'Oyuncuları puanla'),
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
                            onPressed: () =>
                                setState(() => _index = players.length),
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
                        'Oylarımı gönder',
                        icon: LucideIcons.check,
                        onPressed: count == players.length && _mvp != null
                            ? _submit
                            : null,
                      )
                    : Row(
                        children: [
                          if (_index > 0)
                            IconButton(
                              tooltip: 'Önceki oyuncu',
                              icon: const Icon(LucideIcons.chevronLeft),
                              onPressed: () => setState(() => _index--),
                            ),
                          Expanded(
                            child: ActionButton(
                              _index == players.length - 1
                                  ? 'Maçın oyuncusunu seç'
                                  : 'Sonraki oyuncu',
                              onPressed: !_done(players[_index])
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
          'Bu maçtaki performansını her başlık için 1 ile 5 yıldız arasında değerlendir.',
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
        'Maçın oyuncusunu seç. Puanları değiştirmek için kaleme dokun.',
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
                onTap: _submitting
                    ? null
                    : () => setState(() {
                        _mvp = p['member_id'];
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
                        '${_number(_scores[p['member_id']]!.values.reduce((a, b) => a + b) / 6)} / 5',
                      )
                    : Text(
                        'Eksik puan',
                        style: TextStyle(color: context.c.warning),
                      ),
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
