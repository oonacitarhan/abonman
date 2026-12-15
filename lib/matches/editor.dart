part of 'management.dart';

Future<String?> editMatch(
  BuildContext context, {
  Fixture? source,
  bool repeat = false,
}) => push<String>(context, _Editor(source: source, repeat: repeat));

class _Editor extends StatefulWidget {
  const _Editor({required this.source, required this.repeat});
  final Fixture? source;
  final bool repeat;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  bool get edit => widget.source != null && !widget.repeat;
  late Future<List<List<Json>>> options;
  late DateTime kickoff, opens;
  late final TextEditingController title, teamA, teamB;
  late int side, quota;
  late bool scheduled, hasQuota;
  late String colorA, colorB;
  String? venue;

  String suggested() => "${formatTime(kickoff, 'EEEE')} Halı Saha";

  @override
  void initState() {
    super.initState();
    final settings = context.club.settings;
    final m = widget.source;
    final row = m?.row ?? settings;
    final now = DateTime.now().toUtc();
    kickoff =
        m?.kickoff ??
        nextKickoff(now, settings['default_day'], settings['default_time']);
    if (widget.repeat) {
      do {
        kickoff = kickoff.add(const Duration(days: 7));
      } while (!kickoff.isAfter(now));
    }
    scheduled = edit && m!.opens.isAfter(now);
    opens = scheduled ? m!.opens : now.add(const Duration(hours: 1));
    if (!opens.isBefore(kickoff)) {
      opens = kickoff.subtract(const Duration(minutes: 15));
    }
    title = TextEditingController(
      text: m == null
          ? suggested()
          : edit
          ? m.title
          : repeatTitle(m.title),
    );
    side = row['players_per_side'];
    hasQuota = row['gk_quota_enabled'] == true;
    quota = ((row['gk_quota_count'] as int?) ?? 2).clamp(1, 4);
    teamA = TextEditingController(text: row['team_a_name']);
    teamB = TextEditingController(text: row['team_b_name']);
    colorA = row['team_a_color'];
    colorB = row['team_b_color'];
    venue = edit
        ? row['venue_id']
        : row['venue_id'] ?? settings['default_venue_id'];
    options = loadOptions();
  }

  Future<List<List<Json>>> loadOptions() async {
    final id = context.club.id;
    final data = await Future.wait([
      db.from('venues').select('id,name').eq('group_id', id).order('name'),
      db
          .from('seasons')
          .select('id,name,is_active,start_date,end_date')
          .eq('group_id', id)
          .order('is_active', ascending: false)
          .order('start_date', ascending: false)
          .order('id'),
    ]);
    if (!edit) {
      venue ??= data.first.firstOrNull?['id'];
    }
    if (!data.first.any((v) => v['id'] == venue)) venue = null;
    return data;
  }

  @override
  void dispose() {
    title.dispose();
    teamA.dispose();
    teamB.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final club = context.club;
    final m = widget.source;
    final now = DateTime.now().toUtc();
    if (title.text.trim().length < 2 || title.text.trim().length > 80) {
      throw const FormatException('Maç adı 2 ile 80 karakter arasında olmalı.');
    }
    if (!kickoff.isAfter(now) && (!edit || kickoff != m!.kickoff)) {
      throw const FormatException('İleri bir maç saati seç.');
    }
    if (scheduled && (!opens.isAfter(now) || !opens.isBefore(kickoff))) {
      throw const FormatException(
        'Kayıt açılışı şu andan sonra ve maçtan önce olmalı.',
      );
    }
    if (teamA.text.trim().isEmpty || teamB.text.trim().isEmpty) {
      throw const FormatException('İki takımın adını da gir.');
    }
    if (edit) {
      if (side * 2 < m!.main.length ||
          (hasQuota &&
              (m.keepers > quota ||
                  m.main.length - m.keepers > side * 2 - quota))) {
        throw const FormatException(
          'Seçilen kontenjan mevcut kadro için yetersiz.',
        );
      }
      if (m.waiting.isNotEmpty &&
          (side * 2 != m.capacity ||
              hasQuota != m.hasQuota ||
              (hasQuota && quota != m.quota))) {
        throw const FormatException(
          'Yedek sırası varken kontenjan değiştirilemez.',
        );
      }
    }
    final instant = scheduled
        ? opens
        : edit && !m!.opens.isAfter(now)
        ? m.opens
        : now;
    final status = edit && !['open', 'scheduled'].contains(m!.status)
        ? m.status
        : scheduled
        ? 'scheduled'
        : 'open';
    final values = <String, dynamic>{
      'title': title.text.trim(),
      'kickoff_at': kickoff.toIso8601String(),
      'signup_opens_at': instant.toIso8601String(),
      'venue_id': venue,
      'status': status,
      'players_per_side': side,
      'gk_quota_enabled': hasQuota,
      'gk_quota_count': hasQuota ? quota : 2,
      'team_a_name': teamA.text.trim(),
      'team_b_name': teamB.text.trim(),
      'team_a_color': colorA,
      'team_b_color': colorB,
    };
    final String id;
    if (edit) {
      id = m!.id;
      await _update(m, values);
    } else {
      final row = await db
          .from('matches')
          .insert({...values, 'group_id': club.id, 'created_by': club.memberId})
          .select('id')
          .single();
      id = row['id'];
    }
    final message = edit
        ? 'Maç bilgileri güncellendi.'
        : scheduled
        ? 'Maç planlandı.'
        : 'Maç açıldı.';
    await _log(club, id, edit ? 'match_updated' : 'match_created', message);
    if (mounted) {
      toast(context, message);
      Navigator.pop(context, id);
    }
  }

  Future<void> pick({required bool signup}) async {
    final initial = turkeyTime(signup ? opens : kickoff);
    final today = turkeyTime(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: DateTime(
        (initial.year > today.year ? initial.year : today.year) + 5,
      ),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    final result = kickoffInstant(date, time);
    setState(() {
      if (signup) {
        opens = result;
      } else {
        final auto = title.text == suggested();
        kickoff = result;
        if (auto) title.text = suggested();
      }
    });
  }

  Widget timeButton(bool signup) => OutlinedButton.icon(
    icon: const Icon(LucideIcons.calendarDays, size: 18),
    label: Text(formatTime(signup ? opens : kickoff, 'd MMMM y EEEE · HH:mm')),
    onPressed: () => pick(signup: signup),
  );

  Widget select(
    String label,
    List<Json> rows,
    String? value,
    ValueChanged<String?> change,
  ) => DropdownButtonFormField<String>(
    initialValue: value ?? '',
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      const DropdownMenuItem(value: '', child: Text('Belirtilmedi')),
      for (final item in rows)
        DropdownMenuItem(
          value: item['id'] as String,
          child: Text(item['name'], overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (id) => change(id == '' ? null : id),
  );

  Widget count(
    String label,
    int n,
    ValueChanged<int> update, {
    required int min,
    required int max,
  }) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        tooltip: 'Azalt',
        onPressed: n <= min ? null : () => setState(() => update(n - 1)),
        icon: const Icon(LucideIcons.minus, size: 18),
      ),
      Text('$n', style: board(26)),
      IconButton(
        tooltip: 'Artır',
        onPressed: n >= max ? null : () => setState(() => update(n + 1)),
        icon: const Icon(LucideIcons.plus, size: 18),
      ),
    ],
  );

  Widget team(
    TextEditingController controller,
    String label,
    String selected,
    ValueChanged<String> update,
  ) {
    const colors = {
      '#F2F6F3': 'Beyaz',
      '#1C2420': 'Siyah',
      '#22C55E': 'Yeşil',
      '#F97316': 'Turuncu',
      '#EF4444': 'Kırmızı',
      '#3B82F6': 'Mavi',
      '#EAB308': 'Sarı',
      '#991B1B': 'Bordo',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          maxLength: 32,
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
        Wrap(
          children: [
            for (final value in {...colors.keys, selected.toUpperCase()})
              Semantics(
                selected: selected.toUpperCase() == value,
                child: IconButton(
                  tooltip: colors[value] ?? 'Mevcut renk',
                  onPressed: () => setState(() => update(value)),
                  icon: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(
                        int.tryParse(
                              value.replaceFirst('#', 'ff'),
                              radix: 16,
                            ) ??
                            0xff121916,
                      ),
                      border: Border.all(color: context.c.strong),
                    ),
                    child: selected.toUpperCase() == value
                        ? Icon(
                            LucideIcons.check,
                            size: 18,
                            color:
                                [
                                  '#1C2420',
                                  '#991B1B',
                                  '#3B82F6',
                                ].contains(value)
                                ? Colors.white
                                : Colors.black,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        edit
            ? 'Maçı düzenle'
            : widget.repeat
            ? 'Sonraki hafta'
            : 'Yeni maç',
      ),
    ),
    body: SafeArea(
      child: FutureBuilder<List<List<Json>>>(
        future: options,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadError(
              () => setState(() {
                options = loadOptions();
              }),
            );
          }
          if (!snapshot.hasData) return const LoadingView();
          final venues = snapshot.data!.first, seasons = snapshot.data!.last;
          final season = seasonAtKickoff(seasons, kickoff);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              TextField(
                controller: title,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Maç adı',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 20),
              const SectionTitle('Başlama saati'),
              const SizedBox(height: 8),
              timeButton(false),
              const SizedBox(height: 6),
              Text(
                'Türkiye saati',
                style: TextStyle(color: context.c.secondary, fontSize: 14),
              ),
              const SizedBox(height: 6),
              Text(
                season != null
                    ? 'Sezon · $season'
                    : seasons.isEmpty
                    ? 'Sezon eklemek için Yönetim paneli → Sezonlar’a git.'
                    : 'Bu tarih sezon dışında. Maç yalnızca genel istatistiklere eklenir.',
                style: TextStyle(color: context.c.secondary, fontSize: 14),
              ),
              if (venues.isNotEmpty) ...[
                const SizedBox(height: 16),
                select('Saha', venues, venue, (id) => venue = id),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Yönetim panelinden saha ekleyebilirsin.',
                    style: TextStyle(color: context.c.secondary),
                  ),
                ),
              const Divider(height: 36),
              SectionTitle('Kadro · ${side}v$side'),
              count(
                'Takım başına oyuncu',
                side,
                (n) => side = n,
                min: 3,
                max: 15,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Kaleciler için yer ayır'),
                value: hasQuota,
                onChanged: (v) => setState(() => hasQuota = v),
              ),
              if (hasQuota)
                count('Toplam kaleci', quota, (n) => quota = n, min: 1, max: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Kayıt açılışını planla'),
                value: scheduled,
                onChanged: (v) => setState(() => scheduled = v),
              ),
              if (scheduled) timeButton(true),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Takım adları ve renkleri'),
                children: [
                  team(teamA, 'A takımı', colorA, (value) => colorA = value),
                  const SizedBox(height: 12),
                  team(teamB, 'B takımı', colorB, (value) => colorB = value),
                ],
              ),
              const SizedBox(height: 20),
              ActionButton(
                edit
                    ? 'Değişiklikleri kaydet'
                    : scheduled
                    ? 'Maçı planla'
                    : 'Maçı aç',
                onPressed: save,
              ),
            ],
          );
        },
      ),
    ),
  );
}
