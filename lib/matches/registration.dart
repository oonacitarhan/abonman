import 'dart:async';

import 'package:abonman/core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'fixture.dart';
import 'live.dart';

class MatchCard extends StatefulWidget {
  const MatchCard(this.fixture, {super.key, required this.refresh, this.open});
  final Fixture fixture;
  final Refresh refresh;
  final VoidCallback? open;

  @override
  State<MatchCard> createState() => _MatchCardState();
}

class _MatchCardState extends State<MatchCard> {
  Fixture get m => widget.fixture;
  Timer? ticker;
  bool gk = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    tick();
  }

  @override
  void didUpdateWidget(MatchCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!m.hasQuota || m.id != oldWidget.fixture.id) gk = false;
    tick();
  }

  void tick() {
    ticker?.cancel();
    if (m.terminal) return;
    final now = DateTime.now();
    final countdown = m.stateAt(now) == 'scheduled';
    final target = countdown ? m.opens : m.kickoff;
    if (!target.isAfter(now)) return;
    final remain = target.difference(now);
    final step = Duration(seconds: countdown ? 1 : 60);
    ticker = Timer(remain < step ? remain : step, () {
      if (!mounted) return;
      setState(tick);
      if (countdown && !m.opens.isAfter(DateTime.now())) widget.refresh();
    });
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  Future<void> change(String action) async {
    if (busy) return;
    final club = context.club;
    final self = m.registration(club.memberId);
    final active = ['main', 'waitlist'].contains(self?['status']);
    setState(() => busy = true);
    try {
      if (action != 'join' && active) {
        final late =
            self?['status'] == 'main' &&
            m.late(DateTime.now(), club.settings['late_cancel_hours']);
        if (!await confirm(
          context,
          action == 'decline'
              ? 'Gelemiyor musun?'
              : 'Kadrodan ayrılmak istiyor musun?',
          late
              ? 'Bu değişiklik son dakika iptali sayılacak.'
              : self?['status'] == 'waitlist'
              ? 'Yedek sırasındaki yerini kaybedeceksin.'
              : 'Yedekte uygun bir oyuncu varsa yerine geçecek.',
          label: action == 'decline' ? 'Gelemiyorum' : 'Ayrıl',
          danger: true,
        )) {
          return;
        }
      }
      if (!mounted) return;
      final Json result = await db.rpc(
        switch (action) {
          'join' => 'rpc_join_match',
          'decline' => 'rpc_decline_match',
          _ => 'rpc_cancel_registration',
        },
        params: {
          'p_match_id': m.id,
          if (action == 'join') 'p_slot_type': gk ? 'gk' : 'outfield',
        },
      );
      if (!mounted) return;
      final promoted = result['promoted_display_name'];
      final message = switch (action) {
        'join' =>
          result['status'] == 'main'
              ? 'Asil kadroya katıldın.'
              : 'Yedek sırasındasın (#${result['waitlist_position']}).',
        'decline' => 'Gelemeyeceğini bildirdin.',
        _ => 'Kadrodan ayrıldın.',
      };
      toast(
        context,
        promoted == null ? message : '$message $promoted asil kadroya geçti.',
      );
      await widget.refresh();
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openMap() async {
    try {
      if (await launchUrl(m.location!, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      toast(context, 'Harita açılamadı. Saha bağlantısını kontrol et.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final now = DateTime.now();
    final status = m.stateAt(now);
    final (label, color) = switch (status) {
      'open' => ('Kayıt açık', c.accent),
      'scheduled' => ('Planlandı', c.info),
      'locked' => ('Kadro kilitli', c.warning),
      'teams_ready' => ('Takımlar hazır', c.success),
      'started' => ('Maç başladı', c.secondary),
      'cancelled' => ('İptal edildi', c.danger),
      _ => ('Tamamlandı', c.secondary),
    };
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.open != null)
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: widget.open,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        m.title.replaceAll('i', 'İ').toUpperCase(),
                        style: board(32),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Maçı paylaş',
                  onPressed: () =>
                      shareText(context, m.shareMessage(includeRoster: false)),
                  icon: Icon(LucideIcons.share2, size: 19, color: c.secondary),
                ),
              ],
            ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '${m.date} · ${m.time}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                m.format,
                style: TextStyle(
                  color: c.secondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          if (m.venue != null)
            InkWell(
              onTap: m.location == null ? null : openMap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(LucideIcons.mapPin, color: c.secondary, size: 16),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        m.venue!,
                        style: TextStyle(color: c.secondary, fontSize: 15),
                      ),
                    ),
                    if (m.location != null) ...[
                      const SizedBox(width: 6),
                      Icon(
                        LucideIcons.externalLink,
                        size: 14,
                        color: c.secondary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const Divider(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${m.main.length}/${m.capacity}', style: board(28)),
                  const SizedBox(width: 7),
                  Text(
                    'Asil',
                    style: TextStyle(
                      color: c.secondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (status == 'open') ...[
                    Icon(LucideIcons.radio, size: 16, color: color),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Semantics(
            label: 'Kadro doluluğu',
            value: '${m.capacity} kişiden ${m.main.length} kişi',
            child: Row(
              children: [
                for (var i = 0; i < m.capacity; i++)
                  Expanded(
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      height: 8,
                      margin: EdgeInsets.only(
                        right: i < m.capacity - 1 ? 2 : 0,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: i >= m.main.length
                            ? c.pressed
                            : m.terminal
                            ? c.muted
                            : m.main.length >= m.capacity
                            ? c.success
                            : c.accent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (m.waiting.isNotEmpty || m.hasQuota)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 16,
                children: [
                  if (m.hasQuota)
                    Text(
                      'Kaleci ${m.keepers}/${m.quota}',
                      style: TextStyle(color: c.info),
                    ),
                  if (m.waiting.isNotEmpty)
                    Text(
                      '${m.waiting.length} yedek',
                      style: TextStyle(color: c.warning),
                    ),
                ],
              ),
            ),
          if (widget.open != null)
            InkWell(
              onTap: widget.open,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Expanded(child: _Preview(m.main)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Flexible(
                            child: Text(
                              'Maç detayı',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            LucideIcons.arrowRight,
                            size: 17,
                            color: c.secondary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (!m.terminal)
            const SizedBox(height: 16),
          if (!m.terminal) ...actions(now, status),
        ],
      ),
    );
  }

  List<Widget> actions(DateTime now, String status) {
    final club = context.club;
    final c = context.c;
    final self = m.registration(club.memberId);
    final main = self?['status'] == 'main';
    final waiting = self?['status'] == 'waitlist';
    final declined = self?['status'] == 'declined';
    final locked = !club.isAdmin && status == 'locked';
    final lateLock =
        main &&
        !club.isAdmin &&
        club.settings['lock_cancel_inside_threshold'] == true &&
        m.late(now, club.settings['late_cancel_hours']);
    final canJoin = status == 'open';
    final full = m.slotFull(gk);
    return [
      if (status == 'scheduled') ...[
        Text(
          "Kayıt açılışı · ${formatTime(m.opens, 'd MMMM HH:mm')}",
          style: TextStyle(color: c.secondary),
        ),
        Text(countdown(m.opens.difference(now)), style: board(30)),
      ],
      if (main || waiting) ...[
        Row(
          children: [
            Icon(
              main ? LucideIcons.circleCheck : LucideIcons.clock,
              size: 19,
              color: main ? c.success : c.warning,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                main
                    ? (self?['slot_type'] == 'gk'
                          ? 'Kaleci olarak kadrodasın'
                          : 'Asil kadrodasın')
                    : switch (m.position(club.memberId)) {
                        final int place => 'Yedek #$place',
                        null => 'Yedek sırasındasın',
                      },
                style: TextStyle(
                  color: main ? c.success : c.warning,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
        if (waiting)
          Text(
            'Sıran geldiğinde otomatik olarak asil kadroya geçeceksin.',
            style: TextStyle(color: c.secondary),
          ),
        if (lateLock || locked)
          Text(
            'Ayrılmak için yöneticiyle iletişime geç.',
            style: TextStyle(color: c.secondary),
          )
        else if (m.kickoff.isAfter(now))
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: busy ? null : () => change('cancel'),
                child: Text(
                  waiting ? 'Sıradan ayrıl' : 'Kadrodan ayrıl',
                  style: TextStyle(color: c.secondary),
                ),
              ),
              declineButton(),
            ],
          ),
      ] else if (canJoin) ...[
        if (declined)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Gelemeyeceğini bildirdin.',
              style: TextStyle(color: c.secondary),
            ),
          ),
        if (m.hasQuota) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Saha oyuncusu')),
              ButtonSegment(value: true, label: Text('Kaleci')),
            ],
            showSelectedIcon: false,
            selected: {gk},
            onSelectionChanged: busy
                ? null
                : (s) => setState(() => gk = s.first),
          ),
          const SizedBox(height: 12),
        ],
        ActionButton(
          full
              ? 'Yedek sırasına gir'
              : gk
              ? 'Kaleci olarak katıl'
              : 'Kadroya katıl',
          icon: LucideIcons.userPlus,
          onPressed: busy ? null : () => change('join'),
        ),
        if (!declined) declineButton(),
      ] else if (status == 'teams_ready' && widget.open != null)
        OutlinedButton(
          onPressed: widget.open,
          child: const Text('Takımları gör'),
        ),
    ];
  }

  Widget declineButton() => TextButton(
    onPressed: busy ? null : () => change('decline'),
    child: Text('Gelemiyorum', style: TextStyle(color: context.c.secondary)),
  );

  String countdown(Duration duration) {
    String two(int n) => n.toString().padLeft(2, '0');
    final days = duration.inDays;
    return '${days > 0 ? "$days gün " : ""}${two(duration.inHours % 24)}:${two(duration.inMinutes % 60)}:${two(duration.inSeconds % 60)}';
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.players);
  final List<Json> players;
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = ((constraints.maxWidth - 10) / 23).floor().clamp(
          0,
          players.length.clamp(0, 7),
        );
        return SizedBox(
          height: 32,
          child: Stack(
            children: [
              for (int i = 0; i < count; i++)
                Positioned(
                  left: i * 23,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.c.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: PersonAvatar(
                        playerName(players[i]['group_members']),
                        size: 28,
                        url:
                            players[i]['group_members']['profiles']?['avatar_url'],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
