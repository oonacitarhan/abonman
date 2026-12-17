import 'package:abonman/core.dart';

import 'fixture.dart';

/// Opens the admin bottom sheet to create a 2–4 slot availability poll.
Future<bool> openCreatePollSheet(BuildContext context, String groupId) async {
  final created = await sheet<bool>(context, _CreatePollSheet(groupId));
  return created == true;
}

/// Top-of-MatchesPage availability poll strip; renders nothing when no open poll exists.
class PollsStrip extends StatefulWidget {
  const PollsStrip({
    super.key,
    required this.groupId,
    required this.onCreateMatchFromOption,
    this.reloadToken = 0,
  });

  final String groupId;
  final Future<String?> Function(
    DateTime? kickoff,
    String? venueId,
    String title,
  )
  onCreateMatchFromOption;
  final int reloadToken;

  @override
  State<PollsStrip> createState() => _PollsStripState();
}

class _PollsStripState extends State<PollsStrip> {
  List<Json> _polls = const [];
  String? _busyOption;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PollsStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId ||
        oldWidget.reloadToken != widget.reloadToken) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final rows = await db
          .from('match_polls')
          .select(
            'id,title,status,created_at,'
            'match_poll_options(id,label,kickoff_at,venue_id,sort_order,venues(name)),'
            'match_poll_votes(option_id,member_id)',
          )
          .eq('group_id', widget.groupId)
          .eq('status', 'open')
          .order('created_at', ascending: false)
          .limit(5);
      if (!mounted) return;
      setState(() => _polls = rows.cast<Json>());
    } catch (_) {
      // Silently ignore if offline or table not yet migrated.
    }
  }

  Future<void> _toggleVote(String optionId) async {
    if (_busyOption != null) return;
    setState(() => _busyOption = optionId);
    try {
      await db.rpc('rpc_toggle_poll_vote', params: {'p_option_id': optionId});
      await _load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busyOption = null);
    }
  }

  Future<void> _closePoll(Json poll, {String? matchId}) async {
    if (_closing) return;
    if (matchId == null &&
        !await confirm(
          context,
          'Anket kapatılsın mı?',
          'Oyuncular artık bu ankete oy veremeyecek.',
          label: 'Kapat',
          danger: true,
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _closing = true);
    try {
      await db.rpc(
        'rpc_close_match_poll',
        params: {'p_poll_id': poll['id'], 'p_converted_match_id': matchId},
      );
      if (!mounted) return;
      toast(
        context,
        matchId == null
            ? 'Anket kapatıldı.'
            : 'Anket maça çevrildi ve kapatıldı.',
      );
      await _load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  Future<void> _convertOption(Json poll, Json option) async {
    final rawKickoff = option['kickoff_at'] as String?;
    final kickoff = rawKickoff != null
        ? DateTime.tryParse(rawKickoff)?.toUtc()
        : null;
    final venueId = option['venue_id'] as String?;
    final matchId = await widget.onCreateMatchFromOption(
      kickoff,
      venueId,
      (poll['title'] as String?) ?? 'Halı Saha',
    );
    if (!mounted || matchId == null) return;
    await _closePoll(poll, matchId: matchId);
  }

  @override
  Widget build(BuildContext context) {
    if (_polls.isEmpty) return const SizedBox.shrink();
    final club = context.club;
    final c = context.c;
    final capacity = ((club.settings['players_per_side'] as int?) ?? 7) * 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final poll in _polls)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _PollCard(
              poll: poll,
              selfMemberId: club.memberId,
              isAdmin: club.isAdmin,
              capacity: capacity,
              busyOption: _busyOption,
              closing: _closing,
              onVote: _toggleVote,
              onConvert: (opt) => _convertOption(poll, opt),
              onClose: () => _closePoll(poll),
              c: c,
            ),
          ),
      ],
    );
  }
}

class _PollCard extends StatelessWidget {
  const _PollCard({
    required this.poll,
    required this.selfMemberId,
    required this.isAdmin,
    required this.capacity,
    required this.busyOption,
    required this.closing,
    required this.onVote,
    required this.onConvert,
    required this.onClose,
    required this.c,
  });

  final Json poll;
  final String selfMemberId;
  final bool isAdmin;
  final int capacity;
  final String? busyOption;
  final bool closing;
  final ValueChanged<String> onVote;
  final ValueChanged<Json> onConvert;
  final VoidCallback onClose;
  final Palette c;

  @override
  Widget build(BuildContext context) {
    final options =
        List<Json>.of(
          ((poll['match_poll_options'] as List?) ?? const []).cast<Json>(),
        )..sort(
          (a, b) => ((a['sort_order'] as int?) ?? 0).compareTo(
            (b['sort_order'] as int?) ?? 0,
          ),
        );
    final votes = ((poll['match_poll_votes'] as List?) ?? const [])
        .cast<Json>();
    final counts = <String, int>{};
    final myVotes = <String>{};
    for (final v in votes) {
      final optId = v['option_id'] as String?;
      if (optId == null) continue;
      counts[optId] = (counts[optId] ?? 0) + 1;
      if (v['member_id'] == selfMemberId) myVotes.add(optId);
    }
    Json? winner;
    var bestCount = -1;
    for (final opt in options) {
      final cnt = counts[opt['id']] ?? 0;
      if (cnt > bestCount) {
        bestCount = cnt;
        winner = opt;
      }
    }

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.listChecks, size: 19, color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      poll['title'] ?? 'Saat anketi',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Saat anketi · Birden fazla gün seçebilirsin',
                      style: TextStyle(color: c.secondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (isAdmin)
                IconButton(
                  tooltip: 'Anketi kapat',
                  onPressed: closing ? null : onClose,
                  icon: Icon(LucideIcons.x, size: 18, color: c.secondary),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (final opt in options)
            Builder(
              builder: (context) {
                final optId = opt['id'] as String;
                final count = counts[optId] ?? 0;
                final voted = myVotes.contains(optId);
                final venueName = opt['venues']?['name'] as String?;
                final isBusy = busyOption == optId;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: voted ? c.tint(c.accent) : c.field,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: voted
                            ? c.accent.withValues(alpha: 0.45)
                            : c.line,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: isBusy ? null : () => onVote(optId),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  voted
                                      ? LucideIcons.circleCheck
                                      : LucideIcons.circle,
                                  size: 18,
                                  color: voted ? c.accent : c.muted,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        opt['label'] ?? '',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: voted ? c.accent : c.ink,
                                        ),
                                      ),
                                      if (venueName != null)
                                        Text(
                                          venueName,
                                          style: TextStyle(
                                            color: c.secondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '$count/$capacity',
                                  style: board(
                                    18,
                                    color: count >= capacity
                                        ? c.success
                                        : voted
                                        ? c.accent
                                        : c.secondary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                for (var i = 0; i < capacity; i++)
                                  Expanded(
                                    child: Container(
                                      height: 5,
                                      margin: EdgeInsets.only(
                                        right: i < capacity - 1 ? 2 : 0,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(2),
                                        color: i < count
                                            ? (count >= capacity
                                                  ? c.success
                                                  : c.accent)
                                            : c.pressed,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          if (isAdmin && winner != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: ActionButton(
                    'Kazanan saati maça çevir',
                    secondary: true,
                    icon: LucideIcons.calendarPlus,
                    onPressed: closing ? null : () async => onConvert(winner!),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SlotDraft {
  _SlotDraft({required this.kickoff, this.venueId});
  DateTime kickoff;
  String? venueId;
  String get label => formatTime(kickoff, 'd MMM EEEE · HH:mm');
}

class _CreatePollSheet extends StatefulWidget {
  const _CreatePollSheet(this.groupId);
  final String groupId;

  @override
  State<_CreatePollSheet> createState() => _CreatePollSheetState();
}

class _CreatePollSheetState extends State<_CreatePollSheet> {
  String _title = 'Bu hafta ne zaman oynayalım?';
  late final List<_SlotDraft> _slots;
  List<Json> _venues = const [];

  @override
  void initState() {
    super.initState();
    final settings = context.clubRead.settings;
    final now = DateTime.now().toUtc();
    final first = nextKickoff(
      now,
      settings['default_day'] ?? 2,
      settings['default_time'] ?? '21:00',
    );
    final defaultVenue = settings['default_venue_id'] as String?;
    _slots = [
      _SlotDraft(kickoff: first, venueId: defaultVenue),
      _SlotDraft(
        kickoff: first.add(const Duration(days: 1)),
        venueId: defaultVenue,
      ),
    ];
    _loadVenues();
  }

  Future<void> _loadVenues() async {
    try {
      final rows = await db
          .from('venues')
          .select('id,name')
          .eq('group_id', widget.groupId)
          .order('name');
      if (!mounted) return;
      setState(() => _venues = rows.cast<Json>());
    } catch (_) {}
  }

  Future<void> _pickSlotTime(int index) async {
    final initial = turkeyTime(_slots[index].kickoff);
    final today = turkeyTime(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: DateTime(today.year + 2),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    setState(() => _slots[index].kickoff = kickoffInstant(date, time));
  }

  Future<void> _submit() async {
    if (_title.trim().length < 2) {
      throw const FormatException('Anket başlığı en az 2 karakter olmalı.');
    }
    if (_slots.length < 2) {
      throw const FormatException('En az 2 saat seçeneği eklemelisin.');
    }
    await db.rpc(
      'rpc_create_match_poll',
      params: {
        'p_group_id': widget.groupId,
        'p_title': _title.trim(),
        'p_options': [
          for (final slot in _slots)
            {
              'label': slot.label,
              'kickoff_at': slot.kickoff.toIso8601String(),
              if (slot.venueId != null) 'venue_id': slot.venueId,
            },
        ],
      },
    );
    if (mounted) {
      toast(context, 'Saat anketi açıldı.');
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Saat anketi aç'),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: _title,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'Anket başlığı',
            counterText: '',
          ),
          onChanged: (v) => _title = v,
        ),
        const SizedBox(height: 14),
        for (final (i, slot) in _slots.indexed)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.field,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(LucideIcons.calendarDays, size: 17),
                        label: Text(slot.label),
                        onPressed: () => _pickSlotTime(i),
                      ),
                    ),
                    if (_slots.length > 2)
                      IconButton(
                        tooltip: 'Seçeneği sil',
                        onPressed: () => setState(() => _slots.removeAt(i)),
                        icon: Icon(
                          LucideIcons.trash2,
                          size: 18,
                          color: c.danger,
                        ),
                      ),
                  ],
                ),
                if (_venues.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _venues.any((v) => v['id'] == slot.venueId)
                        ? slot.venueId
                        : '',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Saha (isteğe bağlı)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Belirtilmedi'),
                      ),
                      for (final v in _venues)
                        DropdownMenuItem(
                          value: v['id'] as String,
                          child: Text(
                            v['name'],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) =>
                        setState(() => slot.venueId = id == '' ? null : id),
                  ),
                ],
              ],
            ),
          ),
        if (_slots.length < 4)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                final last = _slots.last;
                _slots.add(
                  _SlotDraft(
                    kickoff: last.kickoff.add(const Duration(days: 1)),
                    venueId: last.venueId,
                  ),
                );
              }),
              icon: const Icon(LucideIcons.plus, size: 17),
              label: const Text('Seçenek ekle'),
            ),
          ),
        const SizedBox(height: 12),
        ActionButton(
          'Anketi aç',
          icon: LucideIcons.listChecks,
          onPressed: _submit,
        ),
      ],
    );
  }
}
