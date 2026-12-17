import 'package:abonman/core.dart';

import 'fixture.dart';

/// Compact collapsible Gizli Görev (Secret Match Mission) card for `main` players once `teams_ready`.
class SecretMissionCard extends StatefulWidget {
  const SecretMissionCard({super.key, required this.fixture});
  final Fixture fixture;

  @override
  State<SecretMissionCard> createState() => _SecretMissionCardState();
}

class _SecretMissionCardState extends State<SecretMissionCard> {
  bool _expanded = false;
  bool _loading = true;
  bool _busy = false;
  Json? _mission;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SecretMissionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixture.id != widget.fixture.id) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final club = context.clubRead;
      final row = await db
          .from('match_missions')
          .select('id,mission_code,title,description,rerolled,status')
          .eq('match_id', widget.fixture.id)
          .eq('group_id', club.id)
          .eq('member_id', club.memberId)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _mission = row;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _draw({required bool reroll}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final Json result = await db.rpc(
        'rpc_draw_match_mission',
        params: {'p_match_id': widget.fixture.id, 'p_reroll': reroll},
      );
      if (!mounted) return;
      setState(() {
        _mission = result;
        _expanded = true;
      });
      toast(
        context,
        reroll ? 'Yeni gizli görevin çekildi.' : 'Gizli görevin açıldı.',
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final mission = _mission;
    final canReroll =
        mission != null &&
        mission['rerolled'] != true &&
        widget.fixture.kickoff.isAfter(DateTime.now()) &&
        !widget.fixture.terminal;
    final subtitle = _loading
        ? 'Yükleniyor…'
        : mission == null
        ? 'Maç öncesi gizli görev kartını çek'
        : mission['title'] as String? ?? 'Görev hazır';

    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(LucideIcons.target, size: 19, color: c.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Gizli görev',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.secondary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 18,
                    color: c.muted,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(height: 1, color: c.line),
            Padding(
              padding: const EdgeInsets.all(14),
              child: mission == null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Mevkine özel gizli bir görev çek. Görevin maç bitip oylama açıklanana kadar sadece sana görünür.',
                          style: TextStyle(color: c.secondary, fontSize: 14),
                        ),
                        const SizedBox(height: 12),
                        ActionButton(
                          'Maç kartını çek',
                          icon: LucideIcons.target,
                          loading: _busy,
                          onPressed: () => _draw(reroll: false),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: c.field,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: c.accent.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      mission['title'] ?? '',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  _MissionStatusBadge(
                                    mission['status'] as String?,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                mission['description'] ?? '',
                                style: TextStyle(
                                  color: c.ink,
                                  fontSize: 15,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Sadece sen görebilirsin · Oylama sonunda açıklanır',
                                style: TextStyle(color: c.muted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        if (canReroll) ...[
                          const SizedBox(height: 10),
                          ActionButton(
                            'Değiştir (1 hak)',
                            secondary: true,
                            icon: LucideIcons.refreshCw,
                            loading: _busy,
                            onPressed: () => _draw(reroll: true),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Post-match reveal card listing every player's achieved/missed secret mission.
class MatchMissionsRevealCard extends StatefulWidget {
  const MatchMissionsRevealCard({
    super.key,
    required this.matchId,
    required this.groupId,
  });

  final String matchId;
  final String groupId;

  @override
  State<MatchMissionsRevealCard> createState() =>
      _MatchMissionsRevealCardState();
}

class _MatchMissionsRevealCardState extends State<MatchMissionsRevealCard> {
  List<Json> _missions = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MatchMissionsRevealCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.matchId != widget.matchId ||
        oldWidget.groupId != widget.groupId) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final rows = await db
          .from('match_missions')
          .select(
            'id,member_id,title,description,status,'
            'group_members(id,guest_name,is_guest,profiles(display_name,avatar_url))',
          )
          .eq('match_id', widget.matchId)
          .eq('group_id', widget.groupId)
          .order('status');
      if (!mounted) return;
      setState(() => _missions = rows.cast<Json>());
    } catch (_) {
      // Silently hide if unavailable.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_missions.isEmpty) return const SizedBox.shrink();
    final c = context.c;
    final achievedCount = _missions
        .where((m) => m['status'] == 'achieved')
        .length;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.target, size: 19, color: c.accent),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Gizli görevler',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '$achievedCount/${_missions.length} başardı',
                style: TextStyle(
                  color: c.secondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final row in _missions)
            Builder(
              builder: (context) {
                final member = (row['group_members'] as Json?) ?? const {};
                final name = playerName(member);
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    children: [
                      PersonAvatar(
                        name,
                        url: member['profiles']?['avatar_url'],
                        size: 32,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              "${row['title'] ?? ''} · ${row['description'] ?? ''}",
                              style: TextStyle(
                                color: c.secondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _MissionStatusBadge(row['status'] as String?),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _MissionStatusBadge extends StatelessWidget {
  const _MissionStatusBadge(this.status);
  final String? status;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (label, color, icon) = switch (status) {
      'achieved' => ('Başardı', c.success, LucideIcons.circleCheck),
      'missed' => ('Kaçırdı', c.muted, LucideIcons.circleX),
      _ => ('Aktif', c.warning, LucideIcons.clock),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.tint(color),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
