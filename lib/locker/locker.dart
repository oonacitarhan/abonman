import 'package:abonman/core.dart';
import 'package:abonman/people/data.dart';
import 'package:abonman/people/shared.dart';

import 'h2h.dart';
import 'higher_lower.dart';
import 'kim_bu.dart';
import 'wrapped.dart';

export 'h2h.dart';
export 'higher_lower.dart';
export 'kim_bu.dart';
export 'weather.dart';
export 'wrapped.dart';

class LockerPage extends StatefulWidget {
  const LockerPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<LockerPage> createState() => _LockerPageState();
}

typedef _LockerData = ({
  String periodKey,
  Json kimBuStatus,
  List<Json> kimBuLeaders,
  List<Json> duelLeaders,
  List<Json> predictionLeaders,
});

class _LockerPageState extends State<LockerPage> {
  String _boardTab = 'kim_bu';

  Future<_LockerData> _load(String groupId) async {
    final periodKey = currentKimBuPeriodKey();
    final (kbStatusRaw, kbLbRaw, duelLbRaw, predLbRaw) = await (
      db.rpc(
        'rpc_kim_bu_status',
        params: {'p_group_id': groupId, 'p_period_key': periodKey},
      ),
      db.rpc(
        'rpc_get_minigame_leaderboard',
        params: {'p_group_id': groupId, 'p_game_key': 'kim_bu'},
      ),
      db.rpc(
        'rpc_get_minigame_leaderboard',
        params: {'p_group_id': groupId, 'p_game_key': 'hangisi_yuksek'},
      ),
      db.rpc('rpc_get_prediction_leaderboard', params: {'p_group_id': groupId}),
    ).wait;

    final kbStatus = Map<String, dynamic>.from(kbStatusRaw as Map);
    final kbLb = Map<String, dynamic>.from(kbLbRaw as Map);
    final duelLb = Map<String, dynamic>.from(duelLbRaw as Map);
    final predLb = Map<String, dynamic>.from(predLbRaw as Map);

    return (
      periodKey: periodKey,
      kimBuStatus: kbStatus,
      kimBuLeaders: ((kbLb['leaders'] as List?) ?? const []).cast<Json>(),
      duelLeaders: ((duelLb['leaders'] as List?) ?? const []).cast<Json>(),
      predictionLeaders: ((predLb['leaders'] as List?) ?? const [])
          .cast<Json>(),
    );
  }

  Widget _buildBody(BuildContext context) {
    final club = context.club;
    final c = context.c;

    if (!club.enabled('minigames')) {
      return DetailWidth(
        child: EmptyView(
          'Soyunma Odası kapalı',
          icon: LucideIcons.lock,
          detail: 'Grup yöneticin bu grupta mini oyunları devre dışı bıraktı. Yönetici ayarlarından yeniden açılabilir.',
        ),
      );
    }

    return GroupData<_LockerData>(
      load: _load,
      loadingKind: LoadingKind.general,
      builder: (data, refresh) {
        final kb = data.kimBuStatus;
        final kbWon = kb['won'] == true;
        final kbFinished = kb['finished'] == true;
        final kbAttempts = (kb['attempts'] as num?)?.toInt() ?? 0;
        final kbMax = (kb['max_attempts'] as num?)?.toInt() ?? 6;
        final kbTried = (kb['players_tried'] as num?)?.toInt() ?? 0;
        final kbSolved = (kb['players_solved'] as num?)?.toInt() ?? 0;
        final kbRate = (kb['solve_rate'] as num?)?.toDouble() ?? 0;
        final kbStreak = (kb['streak'] as num?)?.toInt() ?? 0;
        final weekLabel = formatKimBuWeekLabel(data.periodKey);

        final myDuel = data.duelLeaders
            .where((r) => r['member_id'] == club.memberId)
            .firstOrNull;
        final myDuelBest = (myDuel?['best_score'] as num?)?.toInt() ?? 0;
        final topDuel = data.duelLeaders.firstOrNull;

        final activeLeaders = _boardTab == 'kim_bu'
            ? data.kimBuLeaders
            : data.duelLeaders;

        Future<void> openAndRefresh(Widget page) async {
          await push<void>(context, page);
          if (mounted) await refresh();
        }

        return ListView(
          physics: listPhysics,
          padding: pagePadding,
          children: [
            DetailWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.embedded) ...[
                    PageHead(
                      'Soyunma Odası',
                      subtitle:
                          '${club.name} · Haftalık oyunlar ve tahmin ligi',
                    ),
                    gap,
                  ],
                  _KimBuHeroCard(
                    weekLabel: weekLabel,
                    won: kbWon,
                    finished: kbFinished,
                    attempts: kbAttempts,
                    maxAttempts: kbMax,
                    streak: kbStreak,
                    tried: kbTried,
                    solved: kbSolved,
                    solveRate: kbRate,
                    onPlay: () =>
                        openAndRefresh(KimBuPage(periodKey: data.periodKey)),
                  ),
                  gap,
                  _HigherLowerCard(
                    personalBest: myDuelBest,
                    topLeader: topDuel,
                    onPlay: () => openAndRefresh(const HigherLowerPage()),
                  ),
                  gap,
                  Row(
                    children: [
                      Expanded(
                        child: _ShortcutTile(
                          icon: LucideIcons.swords,
                          title: 'Karşı Karşıya',
                          subtitle: 'H2H ve beceri kıyasla',
                          onTap: () => push<void>(
                            context,
                            H2HPage(initialMemberA: club.memberId),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ShortcutTile(
                          icon: LucideIcons.sparkles,
                          title: 'Sezon Özeti',
                          subtitle: '5 kartlık özet poster',
                          onTap: () => push<void>(
                            context,
                            SeasonWrappedPage(memberId: club.memberId),
                          ),
                        ),
                      ),
                    ],
                  ),
                  sectionGap,
                  const SectionTitle('Kâhin Tablosu'),
                  const SizedBox(height: 4),
                  Text(
                    'Maç öncesi skor, MVP ve gol kralı tahminlerinden toplanan puanlar.',
                    style: detailText(context),
                  ),
                  const SizedBox(height: 10),
                  _PredictionLeaderboardCard(
                    leaders: data.predictionLeaders,
                    currentMemberId: club.memberId,
                  ),
                  sectionGap,
                  const SectionTitle('Oyun Sıralaması'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      QuickFilter(
                        'Kim Bu?',
                        _boardTab == 'kim_bu',
                        () => setState(() => _boardTab = 'kim_bu'),
                      ),
                      const SizedBox(width: 8),
                      QuickFilter(
                        'Hangisi Daha Yüksek?',
                        _boardTab == 'hangisi_yuksek',
                        () => setState(() => _boardTab = 'hangisi_yuksek'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (activeLeaders.isEmpty)
                    Panel(
                      child: Text(
                        _boardTab == 'kim_bu'
                            ? 'Henüz Kim Bu? oynayan kimse yok.'
                            : 'Henüz Hangisi Daha Yüksek? skoru kaydedilmedi.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.secondary),
                      ),
                    )
                  else
                    Panel(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final (i, row)
                              in activeLeaders.take(10).indexed) ...[
                            if (i > 0) const Divider(height: 1),
                            _MinigameLeaderRow(
                              rank: i + 1,
                              row: row,
                              isKimBu: _boardTab == 'kim_bu',
                              highlight: row['member_id'] == club.memberId,
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildBody(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Soyunma Odası')),
      body: SafeArea(top: false, child: _buildBody(context)),
    );
  }
}

class _KimBuHeroCard extends StatelessWidget {
  const _KimBuHeroCard({
    required this.weekLabel,
    required this.won,
    required this.finished,
    required this.attempts,
    required this.maxAttempts,
    required this.streak,
    required this.tried,
    required this.solved,
    required this.solveRate,
    required this.onPlay,
  });

  final String weekLabel;
  final bool won;
  final bool finished;
  final int attempts;
  final int maxAttempts;
  final int streak;
  final int tried;
  final int solved;
  final double solveRate;
  final Future<void> Function() onPlay;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final statusText = won
        ? '$attempts/$maxAttempts denemede çözüldü'
        : finished
        ? 'Bu haftaki hak doldu'
        : attempts > 0
        ? '$attempts/$maxAttempts tahmin yapıldı'
        : 'Bu hafta henüz oynamadın';
    final statusColor = won
        ? c.success
        : finished
        ? c.danger
        : attempts > 0
        ? c.warning
        : c.secondary;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Kim Bu?',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: c.tint(c.accent),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                ),
                child: Text(
                  weekLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Haftalık gizli takım arkadaşını 6 tahminde bul.',
            style: TextStyle(color: c.secondary),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.field,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: statusColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tried > 0
                            ? 'Grup çözüm oranı: %${solveRate.round()} ($solved/$tried)'
                            : 'Bu hafta ilk deneyen sen ol.',
                        style: TextStyle(fontSize: 13, color: c.secondary),
                      ),
                    ],
                  ),
                ),
                if (streak > 0) ...[
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('$streak', style: board(24, color: c.accent)),
                      Text(
                        'seri',
                        style: TextStyle(fontSize: 11, color: c.secondary),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          ActionButton(
            finished ? 'Sonucu gör' : 'Oyna',
            icon: finished ? LucideIcons.eye : LucideIcons.play,
            secondary: finished,
            onPressed: onPlay,
          ),
        ],
      ),
    );
  }
}

class _HigherLowerCard extends StatelessWidget {
  const _HigherLowerCard({
    required this.personalBest,
    required this.topLeader,
    required this.onPlay,
  });

  final int personalBest;
  final Json? topLeader;
  final Future<void> Function() onPlay;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final leaderName = topLeader?['display_name'] as String?;
    final leaderScore = (topLeader?['best_score'] as num?)?.toInt() ?? 0;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Hangisi Daha Yüksek?',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Takım arkadaşlarını gerçek maç verileriyle kıyasla, serini büyüt.',
            style: TextStyle(color: c.secondary),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.field,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'En iyi serin',
                        style: TextStyle(fontSize: 12, color: c.secondary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$personalBest',
                        style: board(
                          24,
                          color: personalBest > 0 ? c.accent : c.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.field,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Grup #1',
                        style: TextStyle(fontSize: 12, color: c.secondary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        leaderName != null
                            ? '$leaderName · $leaderScore'
                            : 'Henüz yok',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: leaderName != null ? c.ink : c.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ActionButton(
            'Oyna',
            icon: LucideIcons.flame,
            secondary: true,
            onPressed: onPlay,
          ),
        ],
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return PressableScale(
      child: Panel(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: c.accent),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c.secondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _PredictionLeaderboardCard extends StatelessWidget {
  const _PredictionLeaderboardCard({
    required this.leaders,
    required this.currentMemberId,
  });

  final List<Json> leaders;
  final String currentMemberId;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (leaders.isEmpty) {
      return Panel(
        child: Text(
          'Henüz puanlanan maç tahmini yok. Bir sonraki maçtan önce skorunu tahmin et.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.secondary),
        ),
      );
    }

    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                const SizedBox(width: 24),
                Expanded(
                  child: Text(
                    'Oyuncu',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.secondary,
                    ),
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: Text(
                    'Tam Skor',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.secondary,
                    ),
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    'MVP',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.secondary,
                    ),
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: Text(
                    'Puan',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.secondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final (i, row) in leaders.take(10).indexed) ...[
            if (i > 0) const Divider(height: 1),
            Container(
              color: row['member_id'] == currentMemberId
                  ? c.tint(c.accent)
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${i + 1}',
                      style: board(17, color: i == 0 ? c.accent : c.secondary),
                    ),
                  ),
                  PersonAvatar(
                    (row['display_name'] as String?) ?? 'Oyuncu',
                    url: row['avatar_url'] as String?,
                    size: 30,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      (row['display_name'] as String?) ?? 'Oyuncu',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 58,
                    child: Text(
                      '${row['exact_scores'] ?? 0}',
                      textAlign: TextAlign.right,
                      style: detailText(context),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${row['mvp_hits'] ?? 0}',
                      textAlign: TextAlign.right,
                      style: detailText(context),
                    ),
                  ),
                  SizedBox(
                    width: 58,
                    child: Text(
                      '${row['total_points'] ?? 0}',
                      textAlign: TextAlign.right,
                      style: board(20, color: i == 0 ? c.accent : c.ink),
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

class _MinigameLeaderRow extends StatelessWidget {
  const _MinigameLeaderRow({
    required this.rank,
    required this.row,
    required this.isKimBu,
    required this.highlight,
  });

  final int rank;
  final Json row;
  final bool isKimBu;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final name = (row['display_name'] as String?) ?? 'Oyuncu';
    final wins = (row['wins'] as num?)?.toInt() ?? 0;
    final games = (row['games_played'] as num?)?.toInt() ?? 0;
    final streak = (row['current_streak'] as num?)?.toInt() ?? 0;
    final best = (row['best_score'] as num?)?.toInt() ?? 0;
    final total = (row['total_score'] as num?)?.toInt() ?? 0;

    return Container(
      color: highlight ? c.tint(c.accent) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              '$rank',
              style: board(17, color: rank == 1 ? c.accent : c.secondary),
            ),
          ),
          PersonAvatar(name, url: row['avatar_url'] as String?, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                Text(
                  isKimBu ? '$wins çözüm · Seri $streak' : '$games oyun',
                  style: TextStyle(fontSize: 12, color: c.secondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                isKimBu ? '$total' : '$best',
                style: board(20, color: rank == 1 ? c.accent : c.ink),
              ),
              Text(
                isKimBu ? 'puan' : 'en iyi seri',
                style: TextStyle(fontSize: 11, color: c.secondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
