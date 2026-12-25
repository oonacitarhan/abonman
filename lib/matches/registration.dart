import 'dart:async';

import 'package:abonman/core.dart';
import 'package:abonman/locker/locker.dart'
    show MatchWeatherChip, VenueInfoSheet;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:url_launcher/url_launcher.dart';

import 'fixture.dart';
import 'live.dart';

String _hoursLabel(num hours) => hours == hours.round()
    ? '${hours.round()}'
    : hours.toString().replaceAll('.', ',');

/// Opens the 3-mode WhatsApp / system share sheet for a match.
Future<void> openMatchShareSheet(BuildContext context, Fixture m) async {
  Future<String> buildText(ShareTemplate template) async {
    List<Json>? goals;
    if (template == ShareTemplate.summary && m.status == 'completed') {
      try {
        final rows = await db
            .from('match_goals')
            .select('scorer_member_id,assist_member_id')
            .eq('match_id', m.id);
        goals = rows.cast<Json>();
      } catch (_) {
        // Fall back to summary without goal breakdown if offline.
      }
    }
    return m.shareMessage(
      includeRoster: template == ShareTemplate.roster,
      template: template,
      goals: goals,
    );
  }

  final chosen = await sheet<(ShareTemplate, bool)>(
    context,
    _ShareModeSheet(m),
  );
  if (!context.mounted || chosen == null) return;
  final (template, copyOnly) = chosen;
  final text = await buildText(template);
  if (!context.mounted) return;
  if (copyOnly) {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) toast(context, 'Mesaj panoya kopyalandı.');
    } catch (_) {
      if (context.mounted) toast(context, 'Mesaj kopyalanamadı.');
    }
  } else {
    await shareText(context, text);
  }
}

class _ShareModeSheet extends StatelessWidget {
  const _ShareModeSheet(this.m);
  final Fixture m;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final recommended = m.defaultShareTemplate;
    final options = [
      (
        ShareTemplate.invite,
        'Kayıt çağrısı',
        'Boş yerler, saha notu ve maç bağlantısı',
        LucideIcons.megaphone,
      ),
      (
        ShareTemplate.roster,
        'Kadro ve takımlar',
        m.hasTeams
            ? 'Takım dağılımı ve yedekler'
            : 'Numaralı asil kadro ve yedekler',
        LucideIcons.users,
      ),
      (
        ShareTemplate.summary,
        'Maç özeti',
        'Skor, goller, maçın oyuncusu ve oylama',
        LucideIcons.trophy,
      ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Maçı paylaş'),
        const SizedBox(height: 6),
        Text(
          'WhatsApp veya diğer uygulamalar için şablon seç.',
          style: TextStyle(color: c.secondary, fontSize: 14),
        ),
        const SizedBox(height: 12),
        for (final (template, title, subtitle, icon) in options)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: template == recommended ? c.tint(c.accent) : c.field,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: template == recommended
                      ? c.accent.withValues(alpha: 0.35)
                      : c.line,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Icon(
                  icon,
                  size: 20,
                  color: template == recommended ? c.accent : c.secondary,
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (template == recommended) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Önerilen',
                          style: TextStyle(
                            color: c.onAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Text(subtitle),
                trailing: IconButton(
                  tooltip: 'Kopyala',
                  icon: Icon(LucideIcons.copy, size: 18, color: c.secondary),
                  onPressed: () => Navigator.pop(context, (template, true)),
                ),
                onTap: () => Navigator.pop(context, (template, false)),
              ),
            ),
          ),
      ],
    );
  }
}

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

  bool _defaultGk() =>
      m.hasQuota && context.clubRead.profile['primary_position'] == 'KL';

  @override
  void initState() {
    super.initState();
    gk = _defaultGk();
    tick();
  }

  @override
  void didUpdateWidget(MatchCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!m.hasQuota) {
      gk = false;
    } else if (m.id != oldWidget.fixture.id || !oldWidget.fixture.hasQuota) {
      gk = _defaultGk();
    }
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

  Future<void> _leaveOrDecline({required bool waiting}) async {
    if (busy) return;
    final club = context.clubRead;
    final num lateHours = club.settings['late_cancel_hours'] ?? 3;
    final isLate = !waiting && m.late(DateTime.now(), lateHours);
    final choice = await sheet<String>(
      context,
      Builder(
        builder: (ctx) {
          final c = ctx.c;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(waiting ? 'Sıradan ayrıl' : 'Kadrodan ayrıl'),
              const SizedBox(height: 8),
              Text(
                isLate
                    ? 'Maça ${_hoursLabel(lateHours)} saatten az kaldığı için bu değişiklik son dakika iptali sayılacak.'
                    : waiting
                    ? 'Yedek sırasındaki yerini kaybedeceksin.'
                    : 'Yedekte uygun bir oyuncu varsa yerine geçecek.',
                style: TextStyle(color: isLate ? c.warning : c.secondary),
              ),
              const SizedBox(height: 18),
              ActionButton(
                waiting ? 'Sadece sıradan çık' : 'Sadece kadrodan çık',
                secondary: true,
                danger: true,
                onPressed: () async => Navigator.pop(ctx, 'cancel'),
              ),
              const SizedBox(height: 10),
              ActionButton(
                'Gelemeyeceğim (Gelemeyenlere yaz)',
                danger: true,
                onPressed: () async => Navigator.pop(ctx, 'decline'),
              ),
              const SizedBox(height: 6),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: c.secondary),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Vazgeç'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || choice == null) return;
    await change(choice, skipConfirm: true);
  }

  Future<void> _confirmDecline() async {
    if (busy) return;
    if (!await confirm(
      context,
      'Gelemiyor musun?',
      'Gelemeyenler listesine yazılacaksın. İstediğin zaman fikrini değiştirip kadroya katılabilirsin.',
      label: 'Gelemiyorum',
    )) {
      return;
    }
    if (!mounted) return;
    await change('decline', skipConfirm: true);
  }

  Future<void> change(String action, {bool skipConfirm = false}) async {
    if (busy) return;
    final club = context.clubRead;
    final self = m.registration(club.memberId);
    final active = ['main', 'waitlist'].contains(self?['status']);
    setState(() => busy = true);
    try {
      if (!skipConfirm && action != 'join' && active) {
        final num lateHours = club.settings['late_cancel_hours'] ?? 3;
        final late =
            self?['status'] == 'main' && m.late(DateTime.now(), lateHours);
        if (!await confirm(
          context,
          action == 'decline'
              ? 'Gelemiyor musun?'
              : 'Kadrodan ayrılmak istiyor musun?',
          late
              ? 'Maça ${_hoursLabel(lateHours)} saatten az kaldığı için bu değişiklik son dakika iptali sayılacak.'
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
    if (m.location == null) return;
    try {
      if (await launchUrl(m.location!, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      toast(context, 'Harita açılamadı. Saha bağlantısını kontrol et.');
    }
  }

  Future<void> _openVenueSheet() async {
    final venue = m.venue;
    if (venue == null) return;
    final venueMap =
        (m.row['venues'] as Json?) ??
        <String, dynamic>{
          'name': venue,
          'maps_url': m.location?.toString(),
          'notes': m.venueNotes,
          'latitude': m.venueLat,
          'longitude': m.venueLng,
        };
    await VenueInfoSheet.show(context, venue: venueMap, kickoffUtc: m.kickoff);
  }

  Future<void> _exportCalendar(String status) async {
    final club = context.clubRead;
    final notes = [
      if (m.venueNotes != null) m.venueNotes!,
      if (status == 'scheduled')
        "Kayıt açılışı: ${formatTime(m.opens, 'd MMMM HH:mm')}",
    ].join('\n');
    final slug = m.id.length >= 8 ? m.id.substring(0, 8) : m.id;
    await shareIcsCalendar(
      context,
      uid: m.id,
      title: '${club.name} · ${m.title}',
      startUtc: m.kickoff,
      location: m.venue,
      description: notes.isEmpty ? null : notes,
      url: '${appUrl}mac/${m.id}',
      filename: 'abonman-$slug.ics',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final now = DateTime.now();
    final status = m.stateAt(now);
    final upcomingCalendar =
        !m.terminal &&
        ['scheduled', 'open', 'teams_ready', 'locked'].contains(status);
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DateBlock(m.kickoff),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.open == null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          m.date,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: widget.open,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 40),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              m.title.replaceAll('i', 'İ').toUpperCase(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: board(28),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        Fact(LucideIcons.clock, m.time),
                        Fact(LucideIcons.users, m.format),
                      ],
                    ),
                  ],
                ),
              ),
              if (upcomingCalendar || widget.open != null)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (upcomingCalendar)
                      IconButton(
                        tooltip: 'Takvime ekle',
                        onPressed: () => _exportCalendar(status),
                        icon: Icon(
                          LucideIcons.calendarPlus,
                          size: 19,
                          color: c.secondary,
                        ),
                      ),
                    if (widget.open != null)
                      IconButton(
                        tooltip: 'Maçı paylaş',
                        onPressed: () {
                          final template = m.defaultShareTemplate;
                          shareText(
                            context,
                            m.shareMessage(
                              includeRoster: template == ShareTemplate.roster,
                              template: template,
                            ),
                          );
                        },
                        icon: Icon(
                          LucideIcons.share2,
                          size: 19,
                          color: c.secondary,
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          KitVersus(
            nameA: '${m.row['team_a_name'] ?? 'A'}',
            nameB: '${m.row['team_b_name'] ?? 'B'}',
            colorA: m.row['team_a_color'] as String?,
            colorB: m.row['team_b_color'] as String?,
            scoreA: m.status == 'completed' ? m.row['score_a'] as int? : null,
            scoreB: m.status == 'completed' ? m.row['score_b'] as int? : null,
            large: true,
          ),
          if (m.venue != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap:
                              m.venueNotes != null ||
                                  (m.venueLat != null && m.venueLng != null)
                              ? _openVenueSheet
                              : m.location != null
                              ? openMap
                              : null,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                crossAxisAlignment: m.venueNotes != null
                                    ? CrossAxisAlignment.start
                                    : CrossAxisAlignment.center,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: m.venueNotes != null ? 3 : 0,
                                    ),
                                    child: Icon(
                                      LucideIcons.mapPin,
                                      color: c.secondary,
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          m.venue!,
                                          style: TextStyle(
                                            color: c.ink,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (m.venueNotes != null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 2,
                                            ),
                                            child: Text(
                                              m.venueNotes!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: c.muted,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (m.location != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: c.ink,
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: openMap,
                          icon: Icon(
                            LucideIcons.navigation,
                            size: 15,
                            color: c.accent,
                          ),
                          label: const Text(
                            'Yol tarifi',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (!m.terminal && m.venueLat != null && m.venueLng != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: MatchWeatherChip(
                        lat: m.venueLat,
                        lng: m.venueLng,
                        kickoffUtc: m.kickoff,
                        onTap: _openVenueSheet,
                      ),
                    ),
                ],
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
                  Icon(LucideIcons.users, size: 20, color: c.secondary),
                  const SizedBox(width: 8),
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
                    _BreathingRadioDot(color: color),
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
                    Fact(
                      LucideIcons.hand,
                      'Kaleci ${m.keepers}/${m.quota}',
                      color: c.info,
                    ),
                  if (m.waiting.isNotEmpty)
                    Fact(
                      LucideIcons.clock,
                      '${m.waiting.length} yedek',
                      color: c.warning,
                    ),
                ],
              ),
            ),
          if (widget.open != null)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: widget.open,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Expanded(child: _Preview(m.main, m.row)),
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
    final num lateHours = club.settings['late_cancel_hours'] ?? 3;
    final locked = !club.isAdmin && status == 'locked';
    final lateLock =
        main &&
        !club.isAdmin &&
        club.settings['lock_cancel_inside_threshold'] == true &&
        m.late(now, lateHours);
    final canJoin = status == 'open';
    final full = m.slotFull(gk);
    return [
      if (status == 'scheduled') ...[
        Text(
          "Kayıt açılışı · ${formatTime(m.opens, 'd MMMM HH:mm')}",
          style: TextStyle(color: c.secondary, fontSize: 14),
        ),
        const SizedBox(height: 10),
        _StadiumCountdown(m.opens.difference(now)),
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
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              m.hasQuota
                  ? 'Sıran geldiğinde kendi mevkin (kaleci / saha) için otomatik olarak asil kadroya geçeceksin.'
                  : 'Sıran geldiğinde otomatik olarak asil kadroya geçeceksin.',
              style: TextStyle(color: c.secondary, fontSize: 14),
            ),
          ),
        if (locked)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Kadro yönetici tarafından kilitlendi. Değişiklik için yöneticiyle iletişime geç.',
              style: TextStyle(color: c.warning, fontSize: 14),
            ),
          )
        else if (lateLock)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Maça ${_hoursLabel(lateHours)} saatten az kaldığı için iptal kilitli. Ayrılmak için yöneticiyle iletişime geç.',
              style: TextStyle(color: c.warning, fontSize: 14),
            ),
          )
        else if (m.kickoff.isAfter(now) || club.isAdmin)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: c.secondary),
                onPressed: busy
                    ? null
                    : () => _leaveOrDecline(waiting: waiting),
                icon: const Icon(LucideIcons.logOut, size: 17),
                label: Text(waiting ? 'Sıradan ayrıl' : 'Kadrodan ayrıl'),
              ),
            ),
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
            segments: [
              ButtonSegment(
                value: false,
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Flexible(
                      child: Text(
                        'Saha',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${m.outfieldCount}/${m.outfieldCapacity}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: !gk ? null : c.muted,
                      ),
                    ),
                  ],
                ),
              ),
              ButtonSegment(
                value: true,
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Flexible(
                      child: Text(
                        'Kaleci',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${m.keepers}/${m.quota}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: gk ? null : c.muted,
                      ),
                    ),
                  ],
                ),
              ),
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
        if (!declined)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: c.secondary),
            onPressed: busy ? null : _confirmDecline,
            child: const Text('Gelemiyorum'),
          ),
      ] else if (status == 'teams_ready' && widget.open != null)
        ActionButton(
          'Takımları gör',
          secondary: true,
          icon: LucideIcons.users,
          onPressed: () async => widget.open!(),
        ),
    ];
  }
}

class _BreathingRadioDot extends StatefulWidget {
  const _BreathingRadioDot({required this.color});
  final Color color;

  @override
  State<_BreathingRadioDot> createState() => _BreathingRadioDotState();
}

class _BreathingRadioDotState extends State<_BreathingRadioDot> {
  Timer? _timer;
  bool _dim = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable) {
      _timer?.cancel();
      _timer = null;
      _dim = false;
    } else {
      _timer ??= Timer.periodic(const Duration(milliseconds: 1800), (_) {
        if (mounted) setState(() => _dim = !_dim);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      opacity: disable || !_dim ? 1.0 : 0.35,
      duration: disable ? Duration.zero : const Duration(milliseconds: 900),
      curve: Curves.easeInOut,
      child: Icon(LucideIcons.radio, size: 16, color: widget.color),
    );
  }
}

class _StadiumCountdown extends StatelessWidget {
  const _StadiumCountdown(this.duration);
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final clamped = duration.isNegative ? Duration.zero : duration;
    String two(int n) => n.toString().padLeft(2, '0');
    final days = clamped.inDays;
    final cells = <(String, String)>[
      if (days > 0) (two(days), 'gün'),
      (two(clamped.inHours % 24), 'sa'),
      (two(clamped.inMinutes % 60), 'dk'),
      (two(clamped.inSeconds % 60), 'sn'),
    ];
    return Semantics(
      label: 'Kayıt açılışına kalan süre',
      value: cells.map((e) => '${e.$1} ${e.$2}').join(' '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, cell) in cells.indexed) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Text(':', style: board(22, color: c.muted)),
              ),
            Container(
              constraints: const BoxConstraints(minWidth: 48),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: c.field,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(cell.$1, style: board(26, color: c.ink)),
                  const SizedBox(height: 1),
                  Text(
                    cell.$2,
                    style: TextStyle(
                      color: c.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.players, this.match);
  final List<Json> players;
  final Json match;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxSlots = ((constraints.maxWidth - 14) / 31).floor().clamp(0, 7);
        var count = players.length.clamp(0, maxSlots);
        var overflow = players.length - count;
        if (overflow > 0 && count > 0) {
          final neededWidth = count * 31 + 42;
          if (neededWidth > constraints.maxWidth) {
            count = (count - 1).clamp(0, players.length);
            overflow = players.length - count;
          }
        }
        return SizedBox(
          height: 40,
          child: Stack(
            children: [
              for (int i = 0; i < count; i++)
                Positioned(
                  left: i * 31,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: KitAvatar(
                        playerName(players[i]['group_members']),
                        size: 36,
                        url:
                            players[i]['group_members']['profiles']?['avatar_url'],
                        kit: switch (players[i]['team']) {
                          'A' => match['team_a_color'] as String?,
                          'B' => match['team_b_color'] as String?,
                          _ => null,
                        },
                        keeper: players[i]['slot_type'] == 'gk',
                      ),
                    ),
                  ),
                ),
              if (overflow > 0)
                Positioned(
                  left: count * 31,
                  top: 4,
                  child: Container(
                    height: 32,
                    constraints: const BoxConstraints(minWidth: 32),
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.field,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.strong),
                    ),
                    child: Text(
                      '+$overflow',
                      style: board(13, color: c.secondary),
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
