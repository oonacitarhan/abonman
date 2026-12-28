import 'package:abonman/core.dart';
import 'package:abonman/game/game.dart';
import 'package:abonman/locker/locker.dart' show LockerPage;
import 'package:abonman/people/people.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'carpool.dart';
import 'fee_ledger.dart';
import 'fixture.dart';
import 'live.dart';
import 'management.dart';
import 'missions.dart';
import 'polls.dart';
import 'registration.dart';

const _details =
    '*,venues(name,maps_url,notes,latitude,longitude),seasons(name)';
const _member =
    'group_members(id,user_id,is_guest,guest_name,guest_position,profiles(display_name,avatar_url,primary_position,secondary_position,positions,username,shirt_number))';
const _roster = 'match_registrations(*,waitlist_position,$_member)';

class MatchesPage extends StatelessWidget {
  const MatchesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final groupId = context.club.id;
    return LiveMatches<List<List<Json>>>(
      key: ValueKey(groupId),
      groupId: groupId,
      loadingKind: LoadingKind.matches,
      read: () {
        final cutoff = DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 3))
            .toIso8601String();
        return Future.wait([
          db
              .from('matches')
              .select(
                '$_details,match_registrations(member_id,status,slot_type,team,queue_order,waitlist_position,fee_paid,fee_paid_at,group_members(guest_name,is_guest,profiles(display_name,avatar_url)))',
              )
              .eq('group_id', groupId)
              .gte('kickoff_at', cutoff)
              .inFilter('status', [
                'scheduled',
                'open',
                'teams_ready',
                'locked',
              ])
              .order('kickoff_at')
              .limit(12),
          db
              .from('matches')
              .select(
                '$_details,mvp:group_members!matches_mvp_member_id_fkey(id,guest_name,profiles(display_name))',
              )
              .eq('group_id', groupId)
              .or('kickoff_at.lt.$cutoff,status.in.(completed,cancelled)')
              .order('kickoff_at', ascending: false)
              .limit(15),
        ]);
      },
      builder: (data, refresh) =>
          MatchList(upcoming: data.first, recent: data.last, refresh: refresh),
    );
  }
}

class MatchList extends StatelessWidget {
  const MatchList({
    super.key,
    required this.upcoming,
    required this.recent,
    required this.refresh,
  });
  final List<Json> upcoming;
  final List<Json> recent;
  final Refresh refresh;

  DateTime _nextRepeatKickoff(Fixture latest) {
    final now = DateTime.now().toUtc();
    var next = latest.kickoff;
    do {
      next = next.add(const Duration(days: 7));
    } while (!next.isAfter(now));
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final club = context.club;
    final matches = upcoming.map(Fixture.new).toList();
    final history = recent.map(Fixture.new).toList();
    final latest =
        matches.lastOrNull ??
        history.where((m) => m.status != 'cancelled').firstOrNull;
    Future<void> create([
      Fixture? previous,
      DateTime? initialKickoff,
      String? initialVenueId,
      String? initialTitle,
    ]) async {
      final id = await editMatch(
        context,
        source: previous,
        repeat: previous != null,
        initialKickoff: initialKickoff,
        initialVenueId: initialVenueId,
        initialTitle: initialTitle,
      );
      if (context.mounted && id != null) {
        await push(context, MatchPage(id));
      }
    }

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          PageHead(
            'Maçlar',
            trailing:
                (club.settings['feature_toggles']?['minigames'] != false ||
                    club.isAdmin)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (club.settings['feature_toggles']?['minigames'] !=
                          false)
                        IconButton(
                          tooltip: 'Soyunma Odası',
                          onPressed: () => push(context, const LockerPage()),
                          icon: const Icon(LucideIcons.gamepad2, size: 20),
                        ),
                      if (club.isAdmin) ...[
                        IconButton(
                          tooltip: 'Saat anketi aç',
                          onPressed: () async {
                            if (await openCreatePollSheet(context, club.id)) {
                              await refresh();
                            }
                          },
                          icon: const Icon(LucideIcons.listChecks, size: 20),
                        ),
                        const SizedBox(width: 4),
                        IconButton.filledTonal(
                          tooltip: 'Yeni maç',
                          onPressed: create,
                          icon: const Icon(LucideIcons.plus),
                        ),
                      ],
                    ],
                  )
                : null,
          ),
          const SizedBox(height: 16),
          PollsStrip(
            groupId: club.id,
            reloadToken: upcoming.length + recent.length,
            onCreateMatchFromOption: (kickoff, venueId, title) => editMatch(
              context,
              initialKickoff: kickoff,
              initialVenueId: venueId,
              initialTitle: title,
            ),
          ),
          if (matches.isNotEmpty)
            MatchCard(
              matches.first,
              refresh: refresh,
              open: () => push(context, MatchPage(matches.first.id)),
              key: ValueKey(matches.first.id),
            )
          else
            EmptyView(
              'Yaklaşan maç yok',
              art: EmptyArt.fixture,
              detail: club.isAdmin
                  ? 'Yeni bir maç açtığında oyuncular kadroya katılabilir.'
                  : 'Yönetici maç açtığında tarih, saha ve kadro burada görünecek.',
              action: club.isAdmin
                  ? ActionButton('Yeni maç aç', onPressed: create)
                  : null,
            ),
          if (club.isAdmin && latest != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextButton.icon(
                onPressed: () => create(latest),
                icon: const Icon(LucideIcons.repeat, size: 17),
                label: Text(repeatDateButtonLabel(_nextRepeatKickoff(latest))),
              ),
            ),
          if (matches.length > 1) ...[
            const SizedBox(height: 24),
            const SectionTitle('Sıradaki maçlar'),
            for (final m in matches.skip(1)) _MatchRow(m),
          ],
          if (history.isNotEmpty) ...[
            const SizedBox(height: 24),
            const SectionTitle('Son maçlar'),
            for (final m in history) _MatchRow(m),
          ],
        ],
      ),
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow(this.m);
  final Fixture m;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final row = m.row;
    final scored = m.status == 'completed' && row['score_a'] != null;
    final upcoming = !m.terminal && m.kickoff.isAfter(DateTime.now());
    final mvp = row['mvp'];
    final detail = scored
        ? KitVersus(
            nameA: '${row['team_a_name'] ?? 'A'}',
            nameB: '${row['team_b_name'] ?? 'B'}',
            colorA: row['team_a_color'] as String?,
            colorB: row['team_b_color'] as String?,
            scoreA: row['score_a'] as int?,
            scoreB: row['score_b'] as int?,
            compact: true,
          )
        : m.status == 'cancelled'
        ? Fact(LucideIcons.ban, 'İptal edildi', color: c.danger)
        : m.kickoff.isBefore(DateTime.now())
        ? Fact(LucideIcons.hourglass, 'Sonuç bekleniyor', color: c.warning)
        : Wrap(
            spacing: 14,
            runSpacing: 2,
            children: [
              Fact(LucideIcons.clock, m.time),
              if (m.venue != null) Fact(LucideIcons.mapPin, m.venue!),
            ],
          );
    return InkWell(
      onTap: () => push(context, MatchPage(m.id)),
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            DateBlock(m.kickoff, compact: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  detail,
                  if (mvp != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Fact(
                        LucideIcons.trophy,
                        playerName(mvp),
                        color: c.secondary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (upcoming)
              FillRing(
                value: m.main.length / m.capacity,
                size: 44,
                stroke: 4,
                color: m.main.length >= m.capacity ? c.success : c.accent,
                semanticLabel:
                    'Kadro doluluğu: ${m.capacity} kişiden ${m.main.length} kişi',
                center: Text('${m.main.length}', style: board(17)),
              )
            else
              Icon(LucideIcons.chevronRight, size: 18, color: c.muted),
          ],
        ),
      ),
    );
  }
}

class MatchPage extends StatelessWidget {
  const MatchPage(this.matchId, {super.key});
  final String matchId;
  @override
  Widget build(BuildContext context) {
    final groupId = context.club.id;
    return LiveMatches<List<Json>>(
      key: ValueKey('$groupId-$matchId'),
      matchId: matchId,
      groupId: groupId,
      loadingKind: LoadingKind.matches,
      read: () => db
          .from('matches')
          .select(
            '$_details,$_roster,match_activity_log(message_tr,created_at,actor_member_id,target_member_id,metadata),'
            'match_goals(team,scorer_member_id,assist_member_id,minute,created_at)',
          )
          .eq('id', matchId)
          .eq('group_id', groupId)
          .eq('match_goals.group_id', groupId)
          .order('created_at', referencedTable: 'match_goals', ascending: true)
          .order(
            'created_at',
            referencedTable: 'match_activity_log',
            ascending: false,
          )
          .limit(60, referencedTable: 'match_activity_log'),
      builder: (rows, refresh) {
        if (rows.isEmpty) {
          return Scaffold(
            appBar: AppBar(),
            body: SafeArea(
              child: EmptyView(
                'Maç bulunamadı',
                detail: 'Maç kaldırılmış veya başka bir gruba ait olabilir.',
                action: TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('Geri dön'),
                ),
              ),
            ),
          );
        }
        final m = Fixture(rows.single);
        final goals = (m.row['match_goals'] as List).cast<Json>();
        return DefaultTabController(
          length: 3,
          initialIndex: switch (m.status) {
            'completed' => 2,
            'teams_ready' => 1,
            _ => 0,
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                m.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                IconButton(
                  tooltip: 'Maçı paylaş',
                  icon: const Icon(LucideIcons.share2),
                  onPressed: () => openMatchShareSheet(context, m),
                ),
                if (context.club.isAdmin) ManageMenu(m, refresh: refresh),
              ],
              bottom: TabBar(
                isScrollable:
                    MediaQuery.textScalerOf(context).scale(14) > 17 ||
                    MediaQuery.sizeOf(context).width < 340,
                labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                tabs: const [
                  Tab(text: 'Kadro'),
                  Tab(text: 'Takımlar'),
                  Tab(text: 'Skor ve oy'),
                ],
              ),
            ),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: MatchVoting(
                    match: m.row,
                    roster: m.roster,
                    child: TabBarView(
                      children: [
                        MatchRoster(m, refresh: refresh),
                        TeamsTab(
                          match: m.row,
                          roster: m.roster,
                          goals: goals,
                          refresh: refresh,
                        ),
                        PostGameTab(
                          match: m.row,
                          roster: m.roster,
                          goals: goals,
                          refresh: refresh,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      fullScreen: true,
    );
  }
}

/// Squad tab of the match detail screen.
class MatchRoster extends StatelessWidget {
  const MatchRoster(this.m, {super.key, required this.refresh});
  final Fixture m;
  final Refresh refresh;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = context.club;
    final statusNow = m.stateAt(DateTime.now());
    final admin = club.isAdmin && !m.terminal;
    final showSilentNudge =
        club.isAdmin && statusNow == 'open' && m.main.length < m.capacity;
    final showCarpool = ['open', 'teams_ready', 'locked'].contains(statusNow);
    final showMission =
        club.settings['feature_toggles']?['minigames'] != false &&
        m.status == 'teams_ready' &&
        m.registration(club.memberId)?['status'] == 'main';
    final showFeeLedger =
        club.settings['feature_toggles']?['fee_ledger'] == true &&
        m.status != 'cancelled';
    final logs = (m.row['match_activity_log'] as List).cast<Json>();
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          MatchCard(m, refresh: refresh),
          if (showMission) ...[
            const SizedBox(height: 14),
            SecretMissionCard(fixture: m),
          ],
          if (showCarpool) ...[
            const SizedBox(height: 14),
            CarpoolPanel(fixture: m),
          ],
          if (showFeeLedger) ...[
            const SizedBox(height: 14),
            FeeLedgerPanel(fixture: m, refresh: refresh),
          ],
          for (final (heading, status) in [
            ('Asil kadro', 'main'),
            ('Yedekler', 'waitlist'),
            ('Gelemeyenler', 'declined'),
            ('Gelmedi', 'no_show'),
          ])
            if (status == 'main' || m.withStatus(status).isNotEmpty) ...[
              const SizedBox(height: 22),
              SectionTitle(
                '$heading (${m.withStatus(status).length})',
                trailing: admin && status == 'main'
                    ? IconButton(
                        tooltip: 'Oyuncu ekle',
                        icon: const Icon(LucideIcons.userPlus),
                        onPressed: () => addPlayer(context, m, refresh),
                      )
                    : null,
              ),
              if (status == 'waitlist' && m.hasQuota)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Text(
                    'Kaleci kontenjanı açıkken kaleciler kaleci yerine, saha oyuncuları saha yerine sırayla geçer.',
                    style: TextStyle(color: c.secondary, fontSize: 13),
                  ),
                ),
              if (status == 'main' && m.main.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Henüz kimse kadroya katılmadı.',
                    style: TextStyle(color: c.secondary),
                  ),
                ),
              for (final (i, r) in m.withStatus(status).indexed)
                _PlayerLine(
                  m,
                  r,
                  i + 1,
                  admin && (status == 'main' || status == 'waitlist')
                      ? refresh
                      : null,
                ),
            ],
          if (showSilentNudge) ...[
            const SizedBox(height: 22),
            _SilentRegularsButton(m, refresh: refresh),
          ],
          if (logs.isNotEmpty) ...[
            const SizedBox(height: 24),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'Maç hareketleri',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              children: [
                for (final log in logs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Text(log['message_tr'])),
                        const SizedBox(width: 12),
                        Text(
                          formatTime(
                            DateTime.parse(log['created_at']),
                            'd MMM HH:mm',
                          ),
                          style: TextStyle(color: c.secondary, fontSize: 13),
                        ),
                      ],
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

class _SilentRegularsButton extends StatelessWidget {
  const _SilentRegularsButton(this.m, {required this.refresh});
  final Fixture m;
  final Refresh refresh;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final openSlots = (m.capacity - m.main.length).clamp(0, m.capacity);
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () =>
          sheet<void>(context, _SilentRegularsSheet(m, refresh: refresh)),
      child: Row(
        children: [
          Icon(LucideIcons.bellRing, size: 19, color: c.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Yanıt vermeyenler',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                Text(
                  'Son $openSlots yer · WhatsApp’ta hatırlat veya hızlı ekle',
                  style: TextStyle(color: c.secondary, fontSize: 13),
                ),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 18, color: c.muted),
        ],
      ),
    );
  }
}

class _SilentRegularsSheet extends StatefulWidget {
  const _SilentRegularsSheet(this.m, {required this.refresh});
  final Fixture m;
  final Refresh refresh;

  @override
  State<_SilentRegularsSheet> createState() => _SilentRegularsSheetState();
}

class _SilentRegularsSheetState extends State<_SilentRegularsSheet> {
  late Future<List<Json>> _future;
  final Set<String> _adding = {};
  final Set<String> _added = {};

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Json>> _load() async {
    final rows = await db
        .from('group_members')
        .select(
          'id,user_id,is_guest,guest_name,profiles(display_name,avatar_url,primary_position)',
        )
        .eq('group_id', widget.m.row['group_id'])
        .eq('is_guest', false)
        .not('user_id', 'is', null)
        .isFilter('merged_into_member_id', null);
    final responded = {
      for (final r in widget.m.roster)
        if (['main', 'waitlist', 'declined', 'no_show'].contains(r['status']))
          r['member_id'],
    };
    return rows.cast<Json>().where((r) => !responded.contains(r['id'])).toList()
      ..sort((a, b) => playerName(a).compareTo(playerName(b)));
  }

  Future<void> _quickAdd(Json member) async {
    final id = member['id'] as String;
    if (_adding.contains(id) || _added.contains(id)) return;
    setState(() => _adding.add(id));
    try {
      final isGk =
          widget.m.hasQuota && member['profiles']?['primary_position'] == 'KL';
      final Json result = await db.rpc(
        'rpc_join_match',
        params: {
          'p_match_id': widget.m.id,
          'p_slot_type': isGk ? 'gk' : 'outfield',
          'p_target_member_id': id,
        },
      );
      if (!mounted) return;
      setState(() {
        _adding.remove(id);
        _added.add(id);
      });
      toast(
        context,
        result['status'] == 'main'
            ? '${playerName(member)} asil kadroya eklendi.'
            : '${playerName(member)} yedeğe eklendi (#${result['waitlist_position']}).',
      );
      await widget.refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _adding.remove(id));
      toast(context, errorText(e));
    }
  }

  String _nudgeMessage(List<Json> silent) {
    final openSlots = (widget.m.capacity - widget.m.main.length - _added.length)
        .clamp(0, widget.m.capacity);
    final names = silent.map(playerName).join(', ');
    return [
      '*${widget.m.title}* (${widget.m.date} · ${widget.m.time})',
      if (openSlots > 0) 'Kadroda son $openSlots yer kaldı!',
      'Henüz yanıt vermeyenler: $names',
      'Gelecekseniz uygulamadan katılın:',
      '${appUrl}mac/${widget.m.id}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Yanıt vermeyenler'),
        const SizedBox(height: 6),
        Text(
          'Henüz kadroya katılmayan veya gelemiyorum demeyen grup üyeleri.',
          style: TextStyle(color: c.secondary, fontSize: 14),
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<Json>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return LoadError(
                () => setState(() {
                  _future = _load();
                }),
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final remaining = snapshot.data!
                .where((r) => !_added.contains(r['id']))
                .toList();
            if (remaining.isEmpty) {
              return const EmptyView(
                'Herkes yanıt verdi',
                detail:
                    'Tüm aktif üyeler kadroya katıldı ya da durumunu bildirdi.',
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.38,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: remaining.length,
                    itemBuilder: (ctx, i) {
                      final row = remaining[i];
                      final id = row['id'] as String;
                      final name = playerName(row);
                      final busy = _adding.contains(id);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: PersonAvatar(
                          name,
                          url: row['profiles']?['avatar_url'],
                          size: 36,
                        ),
                        title: Text(name),
                        trailing: IconButton(
                          tooltip: 'Kadroya ekle',
                          onPressed: busy ? null : () => _quickAdd(row),
                          icon: busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(LucideIcons.userPlus, color: c.accent),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                ActionButton(
                  'WhatsApp’ta hatırlat',
                  icon: LucideIcons.copy,
                  onPressed: () async {
                    final msg = _nudgeMessage(remaining);
                    try {
                      await Clipboard.setData(ClipboardData(text: msg));
                      if (context.mounted) {
                        toast(context, 'Hatırlatma mesajı kopyalandı.');
                      }
                    } catch (_) {
                      if (context.mounted) await shareText(context, msg);
                    }
                  },
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _PlayerLine extends StatelessWidget {
  const _PlayerLine(this.m, this.r, this.index, this.adminRefresh);
  final Fixture m;
  final Json r;
  final int index;
  final Refresh? adminRefresh;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final Json member = r['group_members'];
    final profile = member['profiles'];
    final self = context.club.memberId == r['member_id'];
    final name = playerName(member);
    final position = profile?['primary_position'] ?? member['guest_position'];
    final isWaitlist = r['status'] == 'waitlist';
    final waitlistPlace = r['waitlist_position'] as int?;
    final code = r['slot_type'] == 'gk' ? 'KL' : position as String?;
    final kit = switch (r['team']) {
      'A' => m.row['team_a_color'] as String?,
      'B' => m.row['team_b_color'] as String?,
      _ => null,
    };
    final tag = [
      if (member['is_guest'] == true) 'Misafir',
      if (r['team'] == 'A') m.row['team_a_name'],
      if (r['team'] == 'B') m.row['team_b_name'],
      if (r['promoted_at'] != null && r['status'] == 'main') 'Yedekten geçti',
    ].join(' · ');
    final canAdminRemove =
        adminRefresh != null && (!self || !m.kickoff.isAfter(DateTime.now()));
    return InkWell(
      onTap: () => push(context, PlayerPage(r['member_id'])),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                isWaitlist && waitlistPlace != null
                    ? '#$waitlistPlace'
                    : '$index',
                style: board(18, color: isWaitlist ? c.warning : c.muted),
              ),
            ),
            KitAvatar(
              name,
              url: profile?['avatar_url'],
              size: 44,
              kit: kit,
              keeper: code == 'KL',
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    self ? '$name (Sen)' : name,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: self ? c.accent : c.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (code != null) PositionTag(code),
                      if (tag.isNotEmpty)
                        Text(
                          tag,
                          style: TextStyle(color: c.secondary, fontSize: 13),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (canAdminRemove)
              IconButton(
                onPressed: () => removePlayer(context, m, r, adminRefresh!),
                icon: const Icon(LucideIcons.userMinus, size: 18),
                tooltip: 'Kadrodan çıkar',
              )
            else
              Icon(LucideIcons.chevronRight, size: 18, color: c.muted),
          ],
        ),
      ),
    );
  }
}
