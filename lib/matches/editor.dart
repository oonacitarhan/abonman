part of 'management.dart';

Future<String?> editMatch(
  BuildContext context, {
  Fixture? source,
  bool repeat = false,
  DateTime? initialKickoff,
  String? initialVenueId,
  String? initialTitle,
}) => push<String>(
  context,
  _Editor(
    source: source,
    repeat: repeat,
    initialKickoff: initialKickoff,
    initialVenueId: initialVenueId,
    initialTitle: initialTitle,
  ),
);

class _Editor extends StatefulWidget {
  const _Editor({
    required this.source,
    required this.repeat,
    this.initialKickoff,
    this.initialVenueId,
    this.initialTitle,
  });
  final Fixture? source;
  final bool repeat;
  final DateTime? initialKickoff;
  final String? initialVenueId;
  final String? initialTitle;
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

  Duration? _repeatSignupLead(Fixture m, Json settings) {
    final prevOffset = m.kickoff.difference(m.opens);
    final createdRaw = m.row['created_at'] as String?;
    final createdAt = createdRaw != null
        ? DateTime.tryParse(createdRaw)?.toUtc()
        : null;
    final wasScheduled =
        m.status == 'scheduled' ||
        (createdAt != null &&
            m.opens.difference(createdAt).abs() > const Duration(minutes: 2));
    if (wasScheduled &&
        prevOffset >= const Duration(minutes: 15) &&
        prevOffset <= const Duration(days: 30)) {
      return prevOffset;
    }
    final defaultLead = (settings['default_signup_lead_hours'] as num?) ?? 0;
    if (defaultLead > 0) {
      return Duration(seconds: (defaultLead * 3600).round());
    }
    return null;
  }

  DateTime _defaultScheduledOpens(DateTime now, Json settings) {
    final defaultLead = (settings['default_signup_lead_hours'] as num?) ?? 0;
    final lead = defaultLead > 0
        ? Duration(seconds: (defaultLead * 3600).round())
        : const Duration(hours: 48);
    var candidate = kickoff.subtract(lead);
    if (!candidate.isAfter(now)) {
      candidate = now.add(const Duration(hours: 1));
    }
    if (!candidate.isBefore(kickoff)) {
      candidate = kickoff.subtract(const Duration(minutes: 15));
    }
    return candidate;
  }

  @override
  void initState() {
    super.initState();
    final settings = context.clubRead.settings;
    final m = widget.source;
    final row = m?.row ?? settings;
    final now = DateTime.now().toUtc();
    kickoff =
        widget.initialKickoff ??
        m?.kickoff ??
        nextKickoff(now, settings['default_day'], settings['default_time']);
    if (widget.repeat) {
      do {
        kickoff = kickoff.add(const Duration(days: 7));
      } while (!kickoff.isAfter(now));
    }
    if (edit) {
      scheduled = m!.opens.isAfter(now);
      opens = scheduled ? m.opens : now.add(const Duration(hours: 1));
    } else if (widget.repeat && m != null) {
      final lead = _repeatSignupLead(m, settings);
      final candidate = lead == null ? null : kickoff.subtract(lead);
      if (candidate != null &&
          candidate.isAfter(now) &&
          candidate.isBefore(kickoff)) {
        scheduled = true;
        opens = candidate;
      } else {
        scheduled = false;
        opens = _defaultScheduledOpens(now, settings);
      }
    } else {
      final defaultLead = (settings['default_signup_lead_hours'] as num?) ?? 0;
      if (defaultLead > 0) {
        final candidate = kickoff.subtract(
          Duration(seconds: (defaultLead * 3600).round()),
        );
        if (candidate.isAfter(now) && candidate.isBefore(kickoff)) {
          scheduled = true;
          opens = candidate;
        } else {
          scheduled = false;
          opens = now.add(const Duration(hours: 1));
        }
      } else {
        scheduled = false;
        opens = now.add(const Duration(hours: 1));
      }
    }
    if (!opens.isBefore(kickoff)) {
      opens = kickoff.subtract(const Duration(minutes: 15));
    }
    title = TextEditingController(
      text:
          widget.initialTitle ??
          (m == null
              ? suggested()
              : edit
              ? m.title
              : repeatTitle(m.title)),
    );
    side = row['players_per_side'];
    hasQuota = m != null
        ? m.row['gk_quota_enabled'] == true
        : settings['default_gk_quota_enabled'] == true;
    quota =
        ((m != null
                        ? m.row['gk_quota_count']
                        : settings['default_gk_quota_count'])
                    as int? ??
                2)
            .clamp(1, 4);
    teamA = TextEditingController(text: row['team_a_name']);
    teamB = TextEditingController(text: row['team_b_name']);
    colorA = (row['team_a_color'] as String).toUpperCase();
    colorB = (row['team_b_color'] as String).toUpperCase();
    if (colorA == colorB) {
      colorB = kitColors.keys.firstWhere(
        (hex) => hex != colorA,
        orElse: () => '#1C2420',
      );
    }
    venue =
        widget.initialVenueId ??
        (edit
            ? row['venue_id']
            : row['venue_id'] ?? settings['default_venue_id']);
    options = loadOptions();
  }

  Future<List<List<Json>>> loadOptions() async {
    final id = context.clubRead.id;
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

  Future<void> _addVenueInline() async {
    final groupId = context.clubRead.id;
    String vName = '', vUrl = '', vNotes = '';
    final createdId = await sheet<String>(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SectionTitle('Saha ekle'),
          const SizedBox(height: 12),
          TextField(
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Saha adı',
              counterText: '',
            ),
            onChanged: (s) => vName = s,
          ),
          const SizedBox(height: 12),
          TextField(
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Harita bağlantısı (isteğe bağlı)',
              hintText: 'https://',
            ),
            onChanged: (s) => vUrl = s,
          ),
          const SizedBox(height: 12),
          TextField(
            minLines: 2,
            maxLines: 3,
            maxLength: 240,
            decoration: const InputDecoration(
              labelText: 'Adres veya not (isteğe bağlı)',
            ),
            onChanged: (s) => vNotes = s,
          ),
          const SizedBox(height: 14),
          Builder(
            builder: (ctx) => ActionButton(
              'Sahayı kaydet',
              onPressed: () async {
                if (vName.trim().length < 2) {
                  throw const FormatException(
                    'Saha adı en az iki karakter olmalı.',
                  );
                }
                final uri = Uri.tryParse(vUrl.trim());
                if (vUrl.trim().isNotEmpty &&
                    (uri == null ||
                        !['https', 'http'].contains(uri.scheme) ||
                        uri.host.isEmpty)) {
                  throw const FormatException(
                    'Geçerli bir harita bağlantısı gir.',
                  );
                }
                final row = await db
                    .from('venues')
                    .insert({
                      'group_id': groupId,
                      'name': vName.trim(),
                      'maps_url': vUrl.trim().isEmpty ? null : vUrl.trim(),
                      'notes': vNotes.trim().isEmpty ? null : vNotes.trim(),
                    })
                    .select('id')
                    .single();
                if (ctx.mounted) Navigator.pop(ctx, row['id'] as String);
              },
            ),
          ),
        ],
      ),
    );
    if (!mounted || createdId == null) return;
    setState(() {
      venue = createdId;
      options = loadOptions();
    });
    toast(context, 'Saha eklendi ve seçildi.');
  }

  @override
  void dispose() {
    title.dispose();
    teamA.dispose();
    teamB.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final club = context.clubRead;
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
    if (colorA.toUpperCase() == colorB.toUpperCase()) {
      throw const FormatException('İki takım aynı renkte olamaz.');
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
      await _update(m, club.id, values);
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
    key: ValueKey('venue-${rows.length}-${value ?? ''}'),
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
    String otherColor,
    ValueChanged<String> update,
  ) {
    final c = context.c;
    final current = selected.toUpperCase();
    final blocked = otherColor.toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          maxLength: 32,
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
        const SizedBox(height: 4),
        Wrap(
          children: [
            for (final value in {...kitColors.keys, current})
              Builder(
                builder: (context) {
                  final bg = parseKitColor(value);
                  final isSelected = current == value;
                  final isOther = !isSelected && value == blocked;
                  final ring = needsKitRing(bg, c.dark);
                  return Semantics(
                    selected: isSelected,
                    enabled: !isOther,
                    child: IconButton(
                      tooltip: isOther
                          ? '${kitColors[value] ?? 'Renk'} (diğer takımın rengi)'
                          : kitColors[value] ?? 'Mevcut renk',
                      onPressed: isOther
                          ? null
                          : () => setState(() => update(value)),
                      icon: Opacity(
                        opacity: isOther ? 0.3 : 1,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: bg,
                            border: Border.all(
                              color: isSelected
                                  ? c.accent
                                  : ring
                                  ? c.secondary
                                  : c.strong,
                              width: isSelected || ring ? 1.5 : 1,
                            ),
                          ),
                          child: isSelected
                              ? Icon(
                                  LucideIcons.check,
                                  size: 17,
                                  color: kitInk(bg),
                                )
                              : isOther
                              ? Icon(
                                  LucideIcons.ban,
                                  size: 14,
                                  color: kitInk(bg),
                                )
                              : null,
                        ),
                      ),
                    ),
                  );
                },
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
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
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
              final venues = snapshot.data!.first,
                  seasons = snapshot.data!.last;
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
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: venues.isNotEmpty
                            ? select('Saha', venues, venue, (id) => venue = id)
                            : Text(
                                'Henüz kayıtlı saha yok.',
                                style: TextStyle(color: context.c.secondary),
                              ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: _addVenueInline,
                        icon: const Icon(LucideIcons.plus, size: 17),
                        label: const Text('Saha ekle'),
                      ),
                    ],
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
                    count(
                      'Toplam kaleci',
                      quota,
                      (n) => quota = n,
                      min: 1,
                      max: 4,
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Kayıt açılışını planla'),
                    value: scheduled,
                    onChanged: (v) => setState(() {
                      scheduled = v;
                      if (v) {
                        final now = DateTime.now().toUtc();
                        if (!opens.isAfter(now) || !opens.isBefore(kickoff)) {
                          opens = _defaultScheduledOpens(
                            now,
                            context.clubRead.settings,
                          );
                        }
                      }
                    }),
                  ),
                  if (scheduled) timeButton(true),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Takım adları ve renkleri'),
                    children: [
                      team(
                        teamA,
                        'A takımı',
                        colorA,
                        colorB,
                        (value) => colorA = value,
                      ),
                      const SizedBox(height: 12),
                      team(
                        teamB,
                        'B takımı',
                        colorB,
                        colorA,
                        (value) => colorB = value,
                      ),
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
      ),
    ),
  );
}
