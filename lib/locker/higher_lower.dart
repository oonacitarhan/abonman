import 'dart:async';
import 'dart:math';

import 'package:abonman/core.dart';
import 'package:abonman/people/data.dart';
import 'package:abonman/people/shared.dart';
import 'package:flutter/services.dart' show HapticFeedback;

class HigherLowerPage extends StatefulWidget {
  const HigherLowerPage({super.key});

  @override
  State<HigherLowerPage> createState() => _HigherLowerPageState();
}

class _DuelPlayer {
  const _DuelPlayer({
    required this.memberId,
    required this.name,
    required this.avatarUrl,
    required this.subtitle,
    required this.goalkeeper,
    required this.matchesPlayed,
    required this.winRate,
    required this.goals,
    required this.assists,
    required this.overall,
    required this.attendanceRate,
    required this.recentFormRating,
  });

  final String memberId;
  final String name;
  final String? avatarUrl;
  final String subtitle;
  final bool goalkeeper;
  final int matchesPlayed;
  final double? winRate;
  final int goals;
  final int assists;
  final double? overall;
  final double? attendanceRate;
  final double? recentFormRating;
}

class _DuelPrompt {
  const _DuelPrompt({
    required this.id,
    required this.question,
    required this.valueOf,
    required this.format,
  });

  final String id;
  final String question;
  final double? Function(_DuelPlayer p) valueOf;
  final String Function(double v) format;
}

class _DuelRound {
  const _DuelRound({
    required this.prompt,
    required this.left,
    required this.right,
    required this.leftValue,
    required this.rightValue,
  });

  final _DuelPrompt prompt;
  final _DuelPlayer left;
  final _DuelPlayer right;
  final double leftValue;
  final double rightValue;
}

typedef _HigherLowerInit = ({
  List<_DuelPlayer> players,
  List<Json> leaders,
  int personalBest,
});

class _HigherLowerPageState extends State<HigherLowerPage> {
  final _rng = Random();

  Future<_HigherLowerInit>? _future;
  String? _loadedGroupId;

  List<_DuelPlayer> _players = const [];
  List<Json> _leaders = const [];
  int _personalBest = 0;

  _DuelRound? _round;
  String? _lastPairKey;
  int _streak = 0;
  int? _pickedSide; // 0 = left, 1 = right
  bool? _pickedCorrect;
  bool _gameOver = false;
  bool _submittingScore = false;
  bool _isNewBest = false;
  Timer? _advanceTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final groupId = context.club.id;
    if (_loadedGroupId != groupId) {
      _loadedGroupId = groupId;
      _future = _load(groupId);
    }
  }

  @override
  void dispose() {
    _advanceTimer?.cancel();
    super.dispose();
  }

  List<_DuelPrompt> _prompts(bool assistsEnabled) => [
    _DuelPrompt(
      id: 'win_rate',
      question: 'Kimin kazanma oranı daha yüksek?',
      valueOf: (p) => p.matchesPlayed >= 1 ? p.winRate : null,
      format: (v) => '%${v.round()}',
    ),
    _DuelPrompt(
      id: 'goals',
      question: 'Kim daha çok gol attı?',
      valueOf: (p) => p.matchesPlayed >= 1 ? p.goals.toDouble() : null,
      format: (v) => '${v.round()} gol',
    ),
    if (assistsEnabled)
      _DuelPrompt(
        id: 'assists',
        question: 'Kim daha çok asist yaptı?',
        valueOf: (p) => p.matchesPlayed >= 1 ? p.assists.toDouble() : null,
        format: (v) => '${v.round()} asist',
      ),
    _DuelPrompt(
      id: 'overall',
      question: 'Kimin GEN puanı daha yüksek?',
      valueOf: (p) => !p.goalkeeper && (p.overall ?? 0) > 0 ? p.overall : null,
      format: (v) => '${rating(v)} / 10',
    ),
    _DuelPrompt(
      id: 'attendance',
      question: 'Kimin katılım oranı daha iyi?',
      valueOf: (p) => p.attendanceRate,
      format: (v) => '%${v.round()}',
    ),
    _DuelPrompt(
      id: 'recent_form',
      question: 'Kimin son 3 maç formu daha yüksek?',
      valueOf: (p) => !p.goalkeeper ? p.recentFormRating : null,
      format: (v) => '${rating(v)} / 10',
    ),
  ];

  Future<_HigherLowerInit> _load(String groupId) async {
    final club = context.clubRead;
    final (table, cards, formRows, lbRaw) = await (
      standings(groupId, allTime),
      fetchCards(groupId),
      fetchRosterForm(groupId),
      db.rpc(
        'rpc_get_minigame_leaderboard',
        params: {'p_group_id': groupId, 'p_game_key': 'hangisi_yuksek'},
      ),
    ).wait;

    final statById = <String, Json>{
      for (final row in table.players) row['member_id'] as String: row,
    };
    final formById = <String, double>{
      for (final row in formRows)
        if (row['avg_rating'] != null)
          row['member_id'] as String: (row['avg_rating'] as num).toDouble(),
    };

    final players = <_DuelPlayer>[];
    for (final card in cards) {
      final id = card['member_id'] as String?;
      if (id == null) continue;
      final st = statById[id];
      final overall = (card['overall'] as num?)?.toDouble();
      players.add(
        _DuelPlayer(
          memberId: id,
          name: card.name,
          avatarUrl: card['avatar_url'] as String?,
          subtitle: card.rosterSubtitle,
          goalkeeper: card.goalkeeper,
          matchesPlayed: (st?['matches_played'] as num?)?.toInt() ?? 0,
          winRate: (st?['win_rate'] as num?)?.toDouble(),
          goals: (st?['goals'] as num?)?.toInt() ?? 0,
          assists: (st?['assists'] as num?)?.toInt() ?? 0,
          overall: overall != null && overall > 0 ? overall : null,
          attendanceRate: (st?['attendance_rate'] as num?)?.toDouble(),
          recentFormRating: formById[id],
        ),
      );
    }

    final lb = Map<String, dynamic>.from(lbRaw as Map);
    final leaders = ((lb['leaders'] as List?) ?? const []).cast<Json>();
    final mine = leaders
        .where((r) => r['member_id'] == club.memberId)
        .firstOrNull;
    final personalBest = (mine?['best_score'] as num?)?.toInt() ?? 0;

    if (mounted) {
      setState(() {
        _players = players;
        _leaders = leaders;
        _personalBest = personalBest;
        _streak = 0;
        _gameOver = false;
        _pickedSide = null;
        _pickedCorrect = null;
        _isNewBest = false;
        _round = _nextRound(players, club.enabled('assists'));
      });
    }
    return (players: players, leaders: leaders, personalBest: personalBest);
  }

  _DuelRound? _nextRound(List<_DuelPlayer> players, bool assistsEnabled) {
    final prompts = _prompts(assistsEnabled)..shuffle(_rng);
    for (final prompt in prompts) {
      final eligible = [
        for (final p in players)
          if (prompt.valueOf(p) != null) (player: p, val: prompt.valueOf(p)!),
      ];
      if (eligible.length < 2) continue;

      // Try up to 24 random pairs to find two players with distinct values and not repeating last pair.
      ({_DuelPlayer a, _DuelPlayer b, double va, double vb})? fallbackPair;

      for (int attempt = 0; attempt < 24; attempt++) {
        final i = _rng.nextInt(eligible.length);
        var j = _rng.nextInt(eligible.length - 1);
        if (j >= i) j++;
        final first = eligible[i];
        final second = eligible[j];
        if ((first.val - second.val).abs() < 0.001) continue;
        final ids = [first.player.memberId, second.player.memberId]..sort();
        final pairKey = '${prompt.id}:${ids[0]}:${ids[1]}';
        if (pairKey != _lastPairKey) {
          _lastPairKey = pairKey;
          return _DuelRound(
            prompt: prompt,
            left: first.player,
            right: second.player,
            leftValue: first.val,
            rightValue: second.val,
          );
        }
        fallbackPair ??= (
          a: first.player,
          b: second.player,
          va: first.val,
          vb: second.val,
        );
      }

      if (fallbackPair != null) {
        return _DuelRound(
          prompt: prompt,
          left: fallbackPair.a,
          right: fallbackPair.b,
          leftValue: fallbackPair.va,
          rightValue: fallbackPair.vb,
        );
      }
    }
    return null;
  }

  void _pick(int side) {
    final round = _round;
    if (round == null || _pickedSide != null || _gameOver) return;
    unawaited(HapticFeedback.lightImpact());

    final correct = side == 0
        ? round.leftValue >= round.rightValue
        : round.rightValue >= round.leftValue;

    setState(() {
      _pickedSide = side;
      _pickedCorrect = correct;
      if (correct) _streak++;
    });

    _advanceTimer?.cancel();
    if (correct) {
      _advanceTimer = Timer(const Duration(milliseconds: 950), _advanceToNext);
    } else {
      _advanceTimer = Timer(const Duration(milliseconds: 1100), _finishRun);
    }
  }

  void _advanceToNext() {
    if (!mounted || _gameOver) return;
    _advanceTimer?.cancel();
    final assists = context.clubRead.enabled('assists');
    setState(() {
      _pickedSide = null;
      _pickedCorrect = null;
      _round = _nextRound(_players, assists);
    });
  }

  Future<void> _finishRun() async {
    if (!mounted) return;
    _advanceTimer?.cancel();
    final club = context.clubRead;
    final finalStreak = _streak;
    setState(() {
      _gameOver = true;
      _submittingScore = true;
    });
    try {
      final resRaw = await db.rpc(
        'rpc_submit_minigame_score',
        params: {
          'p_group_id': club.id,
          'p_game_key': 'hangisi_yuksek',
          'p_period_key': 'all',
          'p_score': finalStreak,
          'p_attempts': 1,
          'p_won': finalStreak > 0,
        },
      );
      final res = Map<String, dynamic>.from(resRaw as Map);
      final lbRaw = await db.rpc(
        'rpc_get_minigame_leaderboard',
        params: {'p_group_id': club.id, 'p_game_key': 'hangisi_yuksek'},
      );
      final lb = Map<String, dynamic>.from(lbRaw as Map);
      final leaders = ((lb['leaders'] as List?) ?? const []).cast<Json>();
      if (mounted) {
        setState(() {
          _isNewBest = res['is_new_best'] == true && finalStreak > 0;
          _personalBest = (res['best_score'] as num?)?.toInt() ?? _personalBest;
          _leaders = leaders;
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _submittingScore = false);
    }
  }

  Future<void> _restart() async {
    _advanceTimer?.cancel();
    final assists = context.clubRead.enabled('assists');
    setState(() {
      _streak = 0;
      _pickedSide = null;
      _pickedCorrect = null;
      _gameOver = false;
      _isNewBest = false;
      _round = _nextRound(_players, assists);
    });
  }

  Future<void> _retry() async {
    final id = _loadedGroupId;
    if (id == null) return;
    final next = _load(id);
    setState(() => _future = next);
    await next.then<void>((_) {}, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hangisi Daha Yüksek?'),
        actions: [
          if (!_gameOver && _round != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Seri: ',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.secondary,
                      ),
                    ),
                    Text(
                      '$_streak',
                      style: board(24, color: _streak > 0 ? c.accent : c.ink),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_HigherLowerInit>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done &&
                _players.isEmpty) {
              return const LoadingView(kind: LoadingKind.stats);
            }
            if (snapshot.hasError && _players.isEmpty) {
              return LoadError(_retry);
            }

            final round = _round;
            if (round == null) {
              return DetailWidth(
                child: EmptyView(
                  'Henüz yeterli maç verisi yok',
                  icon: LucideIcons.swords,
                  detail: 'Kadro Düellosu için grupta birkaç tamamlanmış maç veya puanlanmış oyuncu gerekiyor.',
                  action: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Geri dön'),
                  ),
                ),
              );
            }

            if (_gameOver) {
              return ListView(
                padding: pagePadding,
                children: [
                  DetailWidth(
                    child: _GameOverView(
                      streak: _streak,
                      personalBest: _personalBest,
                      isNewBest: _isNewBest,
                      submitting: _submittingScore,
                      lastRound: round,
                      leaders: _leaders,
                      onRestart: _restart,
                    ),
                  ),
                ],
              );
            }

            final revealed = _pickedSide != null;
            return ListView(
              padding: pagePadding,
              children: [
                DetailWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Rekorun: $_personalBest',
                              style: detailText(context),
                            ),
                          ),
                          if (revealed && _pickedCorrect == true)
                            TextButton(
                              onPressed: _advanceToNext,
                              child: const Text('Sonraki'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        round.prompt.question,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 520;
                          final leftCard = _DuelPanel(
                            player: round.left,
                            value: round.leftValue,
                            formattedValue: round.prompt.format(
                              round.leftValue,
                            ),
                            revealed: revealed,
                            isWinner: round.leftValue >= round.rightValue,
                            picked: _pickedSide == 0,
                            onTap: () => _pick(0),
                          );
                          final rightCard = _DuelPanel(
                            player: round.right,
                            value: round.rightValue,
                            formattedValue: round.prompt.format(
                              round.rightValue,
                            ),
                            revealed: revealed,
                            isWinner: round.rightValue >= round.leftValue,
                            picked: _pickedSide == 1,
                            onTap: () => _pick(1),
                          );
                          final vsBadge = Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: c.field,
                              shape: BoxShape.circle,
                              border: Border.all(color: c.strong),
                            ),
                            child: Center(
                              child: Text(
                                'VS',
                                style: board(15, color: c.secondary),
                              ),
                            ),
                          );

                          if (wide) {
                            return IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: leftCard),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: Center(child: vsBadge),
                                  ),
                                  Expanded(child: rightCard),
                                ],
                              ),
                            );
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              leftCard,
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    const Expanded(child: Divider(height: 1)),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      child: vsBadge,
                                    ),
                                    const Expanded(child: Divider(height: 1)),
                                  ],
                                ),
                              ),
                              rightCard,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      if (revealed)
                        Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _pickedCorrect == true
                                    ? LucideIcons.check
                                    : LucideIcons.x,
                                size: 18,
                                color: _pickedCorrect == true
                                    ? c.success
                                    : c.danger,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _pickedCorrect == true
                                    ? 'Doğru! Seri devam ediyor.'
                                    : 'Yanlış — seri sona erdi.',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: _pickedCorrect == true
                                      ? c.success
                                      : c.danger,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Text(
                          'Daha yüksek değere sahip olduğunu düşündüğün oyuncuya dokun.',
                          textAlign: TextAlign.center,
                          style: detailText(context),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DuelPanel extends StatelessWidget {
  const _DuelPanel({
    required this.player,
    required this.value,
    required this.formattedValue,
    required this.revealed,
    required this.isWinner,
    required this.picked,
    required this.onTap,
  });

  final _DuelPlayer player;
  final double value;
  final String formattedValue;
  final bool revealed;
  final bool isWinner;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduce = MediaQuery.disableAnimationsOf(context);

    Color borderColor = c.line;
    Color bgColor = c.surface;
    Color valueColor = c.ink;

    if (revealed) {
      if (isWinner) {
        borderColor = c.success;
        bgColor = c.tint(c.success);
        valueColor = c.success;
      } else if (picked) {
        borderColor = c.danger;
        bgColor = c.tint(c.danger);
        valueColor = c.danger;
      } else {
        valueColor = c.secondary;
      }
    }

    return PressableScale(
      enabled: !revealed,
      onTap: revealed ? null : onTap,
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
        curve: const Cubic(0.23, 1, 0.32, 1),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: borderColor,
            width: revealed && (isWinner || picked) ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PersonAvatar(player.name, url: player.avatarUrl, size: 60),
            const SizedBox(height: 12),
            Text(
              player.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            if (player.subtitle.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                player.subtitle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: detailText(context),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: Center(
                child: revealed
                    ? TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: 1),
                        duration: reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 260),
                        curve: const Cubic(0.23, 1, 0.32, 1),
                        builder: (context, t, _) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * 8),
                            child: Text(
                              formattedValue,
                              style: board(38, color: valueColor),
                            ),
                          ),
                        ),
                      )
                    : Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: c.field,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.strong),
                        ),
                        child: Text(
                          'Seç',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GameOverView extends StatelessWidget {
  const _GameOverView({
    required this.streak,
    required this.personalBest,
    required this.isNewBest,
    required this.submitting,
    required this.lastRound,
    required this.leaders,
    required this.onRestart,
  });

  final int streak;
  final int personalBest;
  final bool isNewBest;
  final bool submitting;
  final _DuelRound lastRound;
  final List<Json> leaders;
  final Future<void> Function() onRestart;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final topFive = leaders.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Text(
                'Seri sona erdi',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: c.secondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$streak',
                style: board(64, color: streak > 0 ? c.accent : c.ink),
              ),
              const SizedBox(height: 4),
              if (isNewBest)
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
                    'Yeni kişisel rekor',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                )
              else
                Text('En iyi serin: $personalBest', style: detailText(context)),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text(
                lastRound.prompt.question,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: c.secondary),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          lastRound.left.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          lastRound.prompt.format(lastRound.leftValue),
                          style: board(
                            20,
                            color: lastRound.leftValue >= lastRound.rightValue
                                ? c.success
                                : c.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 1, height: 32, color: c.line),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          lastRound.right.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          lastRound.prompt.format(lastRound.rightValue),
                          style: board(
                            20,
                            color: lastRound.rightValue >= lastRound.leftValue
                                ? c.success
                                : c.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              ActionButton(
                'Tekrar oyna',
                icon: LucideIcons.rotateCcw,
                loading: submitting,
                onPressed: onRestart,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionTitle('Grup ilk 5'),
        const SizedBox(height: 10),
        if (topFive.isEmpty)
          Panel(
            child: Text(
              'Henüz kayıtlı skor yok.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.secondary),
            ),
          )
        else
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, row) in topFive.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 26,
                          child: Text(
                            '${i + 1}',
                            style: board(
                              18,
                              color: i == 0 ? c.accent : c.secondary,
                            ),
                          ),
                        ),
                        PersonAvatar(
                          (row['display_name'] as String?) ?? 'Oyuncu',
                          url: row['avatar_url'] as String?,
                          size: 34,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            (row['display_name'] as String?) ?? 'Oyuncu',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          '${row['best_score'] ?? 0}',
                          style: board(22, color: i == 0 ? c.accent : c.ink),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
