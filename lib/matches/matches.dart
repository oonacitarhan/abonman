import 'package:abonman/core.dart';
import 'package:abonman/game/game.dart';
import 'package:abonman/people/people.dart';

import 'fixture.dart';
import 'live.dart';
import 'management.dart';
import 'registration.dart';

const _details = '*,venues(name,maps_url),seasons(name)';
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
      read: () {
        final cutoff = DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 3))
            .toIso8601String();
        return Future.wait([
          db
              .from('matches')
              .select(
                '$_details,match_registrations(member_id,status,slot_type,queue_order,waitlist_position,group_members(guest_name,is_guest,profiles(display_name,avatar_url)))',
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
                '$_details,mvp:group_members!matches_mvp_member_id_fkey(guest_name,profiles(display_name))',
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

  @override
  Widget build(BuildContext context) {
    final club = context.club;
    final matches = upcoming.map(Fixture.new).toList();
    final history = recent.map(Fixture.new).toList();
    final latest =
        matches.lastOrNull ??
        history.where((m) => m.status != 'cancelled').firstOrNull;
    Future<void> create([Fixture? previous]) async {
      final id = await editMatch(
        context,
        source: previous,
        repeat: previous != null,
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
            subtitle: club.name,
            trailing: club.isAdmin
                ? IconButton.filledTonal(
                    tooltip: 'Yeni maç',
                    onPressed: create,
                    icon: const Icon(LucideIcons.plus),
                  )
                : null,
          ),
          const SizedBox(height: 20),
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
              icon: LucideIcons.calendarDays,
              detail: club.isAdmin
                  ? 'Yeni bir maç açtığında oyuncular kadroya katılabilir.'
                  : 'Yönetici maç açtığında tarih, saha ve kadro burada görünecek.',
              action: club.isAdmin
                  ? ActionButton('Yeni maç aç', onPressed: create)
                  : null,
            ),
          if (club.isAdmin && latest != null)
            TextButton.icon(
              onPressed: () => create(latest),
              icon: const Icon(LucideIcons.repeat, size: 17),
              label: const Text('Sonraki haftayı aç'),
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
    final mvp = row['mvp'];
    final subtitle = [
      if (scored)
        "${row['team_a_name']} – ${row['team_b_name']}"
      else if (m.status == 'cancelled')
        'İptal edildi'
      else if (m.kickoff.isBefore(DateTime.now()))
        'Sonuç bekleniyor'
      else ...[
        m.time,
        if (m.venue != null) m.venue!,
      ],
    ].join(' · ');
    return InkWell(
      onTap: () => push(context, MatchPage(m.id)),
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(formatTime(m.kickoff, 'dd'), style: board(24)),
                Text(
                  formatTime(m.kickoff, 'MMM'),
                  style: TextStyle(
                    color: c.secondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),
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
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: m.status == 'cancelled' ? c.danger : c.secondary,
                      fontSize: 14,
                    ),
                  ),
                  if (mvp != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Icon(LucideIcons.trophy, size: 14, color: c.muted),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              playerName(mvp),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: c.secondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (scored)
              Text("${row['score_a']} – ${row['score_b']}", style: board(24))
            else if (!m.terminal && m.kickoff.isAfter(DateTime.now()))
              Text(
                '${m.main.length}/${m.capacity}',
                style: board(22, color: c.secondary),
              ),
            const SizedBox(width: 6),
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
      read: () => db
          .from('matches')
          .select(
            '$_details,$_roster,match_activity_log(message_tr,created_at)',
          )
          .eq('id', matchId)
          .eq('group_id', groupId)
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
                  tooltip: 'Kadroyu paylaş',
                  icon: const Icon(LucideIcons.share2),
                  onPressed: () =>
                      shareText(context, m.shareMessage(includeRoster: true)),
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
              child: TabBarView(
                children: [
                  _Roster(m, refresh: refresh),
                  TeamsTab(match: m.row, roster: m.roster, refresh: refresh),
                  PostGameTab(match: m.row, roster: m.roster, refresh: refresh),
                ],
              ),
            ),
          ),
        );
      },
      fullScreen: true,
    );
  }
}

class _Roster extends StatelessWidget {
  const _Roster(this.m, {required this.refresh});
  final Fixture m;
  final Refresh refresh;
  @override
  Widget build(BuildContext context) {
    final admin = context.club.isAdmin && !m.terminal;
    final logs = (m.row['match_activity_log'] as List).cast<Json>();
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          MatchCard(m, refresh: refresh),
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
              if (status == 'main' && m.main.isEmpty)
                Text(
                  'Henüz kimse kadroya katılmadı.',
                  style: TextStyle(color: context.c.secondary),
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
                          style: TextStyle(
                            color: context.c.secondary,
                            fontSize: 13,
                          ),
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
    final tag = [
      if (r['slot_type'] == 'gk')
        'Kaleci'
      else if (position != null)
        const {
          'KL': 'Kaleci',
          'DEF': 'Defans',
          'ORT': 'Orta saha',
          'FOR': 'Forvet',
        }[position],
      if (member['is_guest'] == true) 'Misafir',
      if (r['team'] == 'A') m.row['team_a_name'],
      if (r['team'] == 'B') m.row['team_b_name'],
      if (r['promoted_at'] != null && r['status'] == 'main') 'Yedekten geçti',
    ].join(' · ');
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
                '$index',
                style: TextStyle(
                  color: r['status'] == 'waitlist' ? c.warning : c.secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            PersonAvatar(name, url: profile?['avatar_url'], size: 36),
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
                  if (tag.isNotEmpty)
                    Text(tag, style: TextStyle(color: c.secondary)),
                ],
              ),
            ),
            if (adminRefresh != null && !self)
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
