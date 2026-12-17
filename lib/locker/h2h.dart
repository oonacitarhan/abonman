import 'dart:async';

import 'package:abonman/core.dart';
import 'package:abonman/game/balance.dart' show skills;
import 'package:abonman/people/data.dart';
import 'package:abonman/people/shared.dart';
import 'package:flutter/services.dart' show HapticFeedback;

class H2HPage extends StatefulWidget {
  const H2HPage({
    super.key,
    required this.initialMemberA,
    this.initialMemberB,
    this.initialSeasonId,
  });

  final String initialMemberA;
  final String? initialMemberB;
  final String? initialSeasonId;

  @override
  State<H2HPage> createState() => _H2HPageState();
}

typedef _H2HMeta = ({List<Json> cards, List<Json> seasons});

class _H2HPageState extends State<H2HPage> {
  Future<_H2HMeta>? _metaFuture;
  Future<Json>? _statsFuture;
  String? _loadedGroupId;

  List<Json> _cards = const [];
  List<Json> _seasons = const [];
  late String _memberA = widget.initialMemberA;
  String? _memberB;
  String? _seasonId;

  @override
  void initState() {
    super.initState();
    _memberB = widget.initialMemberB;
    _seasonId = widget.initialSeasonId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final groupId = context.club.id;
    if (_loadedGroupId != groupId) {
      _loadedGroupId = groupId;
      _metaFuture = _loadMeta(groupId);
    }
  }

  Future<_H2HMeta> _loadMeta(String groupId) async {
    final (cards, seasonsRaw) = await (
      fetchCards(groupId),
      db
          .from('seasons')
          .select('id,name,is_active,start_date')
          .eq('group_id', groupId)
          .order('is_active', ascending: false)
          .order('start_date', ascending: false),
    ).wait;

    final sortedCards = [...cards]
      ..sort((a, b) => comparePlayers(a, b, const ['name']));
    final seasons = (seasonsRaw as List).cast<Json>();

    var nextA = _memberA;
    if (!sortedCards.any((p) => p['member_id'] == nextA) &&
        sortedCards.isNotEmpty) {
      nextA = sortedCards.first['member_id'] as String;
    }
    var nextB = _memberB;
    if (nextB == null ||
        nextB == nextA ||
        !sortedCards.any((p) => p['member_id'] == nextB)) {
      nextB = sortedCards
          .where((p) => p['member_id'] != nextA)
          .map((p) => p['member_id'] as String)
          .firstOrNull;
    }

    if (mounted) {
      setState(() {
        _cards = sortedCards;
        _seasons = seasons;
        _memberA = nextA;
        _memberB = nextB;
        _statsFuture = nextB != null
            ? _loadStats(groupId, nextA, nextB, _seasonId)
            : null;
      });
    }
    return (cards: sortedCards, seasons: seasons);
  }

  Future<Json> _loadStats(
    String groupId,
    String a,
    String b,
    String? seasonId,
  ) async {
    final raw = await db.rpc(
      'rpc_get_h2h_stats',
      params: {
        'p_group_id': groupId,
        'p_member_a': a,
        'p_member_b': b,
        'p_season_id': seasonId,
      },
    );
    return Map<String, dynamic>.from(raw as Map);
  }

  void _reloadStats() {
    final groupId = _loadedGroupId;
    final b = _memberB;
    if (groupId == null || b == null) return;
    setState(() {
      _statsFuture = _loadStats(groupId, _memberA, b, _seasonId);
    });
  }

  Future<void> _refresh() async {
    final groupId = _loadedGroupId;
    if (groupId == null) return;
    final meta = _loadMeta(groupId);
    setState(() => _metaFuture = meta);
    await meta.then<void>((_) {}, onError: (Object _) {});
  }

  void _swapPlayers() {
    final b = _memberB;
    if (b == null) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      final prevA = _memberA;
      _memberA = b;
      _memberB = prevA;
      _statsFuture = _loadStats(
        _loadedGroupId!,
        _memberA,
        _memberB!,
        _seasonId,
      );
    });
  }

  Future<void> _pickPlayer(bool isSlotA) async {
    final excluded = isSlotA ? _memberB : _memberA;
    final selected = await sheet<String>(
      context,
      _PlayerPickerSheet(
        title: isSlotA ? '1. Oyuncuyu seç' : '2. Oyuncuyu seç',
        players: _cards.where((p) => p['member_id'] != excluded).toList(),
        currentId: isSlotA ? _memberA : _memberB,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (isSlotA) {
        _memberA = selected;
      } else {
        _memberB = selected;
      }
      if (_memberB != null && _loadedGroupId != null) {
        _statsFuture = _loadStats(
          _loadedGroupId!,
          _memberA,
          _memberB!,
          _seasonId,
        );
      }
    });
  }

  Json? _cardOf(String? memberId) =>
      _cards.where((p) => p['member_id'] == memberId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = context.club;
    final showSkills = club.enabled('attribute_cards');

    return Scaffold(
      appBar: AppBar(title: const Text('Karşı Karşıya')),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_H2HMeta>(
          future: _metaFuture,
          builder: (context, metaSnap) {
            if (metaSnap.connectionState != ConnectionState.done &&
                _cards.isEmpty) {
              return const LoadingView(kind: LoadingKind.stats);
            }
            if (metaSnap.hasError && _cards.isEmpty) {
              return LoadError(_refresh);
            }

            if (_cards.length < 2 || _memberB == null) {
              return DetailWidth(
                child: EmptyView(
                  'Karşılaştırma için en az 2 oyuncu gerekli',
                  icon: LucideIcons.users,
                  detail: 'Grupta başka bir oyuncu katıldığında kafa kafaya istatistikleri burada görebilirsin.',
                  action: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Geri dön'),
                  ),
                ),
              );
            }

            final cardA = _cardOf(_memberA);
            final cardB = _cardOf(_memberB);
            final colorA = c.accent;
            final colorB = c.info;

            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: listPhysics,
                padding: pagePadding,
                children: [
                  DetailWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _PlayerPairBar(
                          cardA: cardA,
                          cardB: cardB,
                          colorA: colorA,
                          colorB: colorB,
                          onPickA: () => _pickPlayer(true),
                          onPickB: () => _pickPlayer(false),
                          onSwap: _swapPlayers,
                        ),
                        if (_seasons.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String?>(
                            key: ValueKey(_seasonId),
                            initialValue: _seasonId,
                            icon: const Icon(LucideIcons.chevronDown, size: 18),
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              prefixIcon: Icon(
                                LucideIcons.calendarDays,
                                size: 17,
                              ),
                            ),
                            isExpanded: true,
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Tüm zamanlar'),
                              ),
                              for (final s in _seasons)
                                DropdownMenuItem<String?>(
                                  value: s['id'] as String,
                                  child: Text(
                                    "${s['name']}${s['is_active'] == true ? ' · Aktif' : ''}",
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (next) {
                              if (next == _seasonId) return;
                              setState(() => _seasonId = next);
                              _reloadStats();
                            },
                          ),
                        ],
                        const SizedBox(height: 16),
                        FutureBuilder<Json>(
                          future: _statsFuture,
                          builder: (context, statSnap) {
                            if (statSnap.connectionState !=
                                ConnectionState.done) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 24),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            }
                            if (statSnap.hasError) {
                              return LoadError(_reloadStats);
                            }
                            final stats = statSnap.data;
                            if (stats == null) return const SizedBox.shrink();

                            final together =
                                (stats['together'] as Map?)
                                    ?.cast<String, dynamic>() ??
                                const <String, dynamic>{};
                            final against =
                                (stats['against'] as Map?)
                                    ?.cast<String, dynamic>() ??
                                const <String, dynamic>{};
                            final recent =
                                ((stats['recent_matches'] as List?) ?? const [])
                                    .cast<Json>();
                            final nameA =
                                (stats['member_a_name'] as String?) ??
                                cardA?.name ??
                                'Oyuncu A';
                            final nameB =
                                (stats['member_b_name'] as String?) ??
                                cardB?.name ??
                                'Oyuncu B';

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _TogetherCard(together: together),
                                const SizedBox(height: 12),
                                _AgainstCard(
                                  against: against,
                                  nameA: nameA,
                                  nameB: nameB,
                                  colorA: colorA,
                                  colorB: colorB,
                                ),
                                if (showSkills &&
                                    cardA != null &&
                                    cardB != null) ...[
                                  const SizedBox(height: 20),
                                  const SectionTitle('Yetenek karşılaştırması'),
                                  const SizedBox(height: 10),
                                  _DualSkillCard(
                                    cardA: cardA,
                                    cardB: cardB,
                                    colorA: colorA,
                                    colorB: colorB,
                                  ),
                                ],
                                const SizedBox(height: 20),
                                const SectionTitle('Son ortak maçlar'),
                                const SizedBox(height: 10),
                                if (recent.isEmpty)
                                  Panel(
                                    child: Text(
                                      'Seçilen dönemde birlikte veya rakip olarak oynanan tamamlanmış maç yok.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: c.secondary),
                                    ),
                                  )
                                else
                                  Panel(
                                    padding: EdgeInsets.zero,
                                    child: Column(
                                      children: [
                                        for (final (i, m)
                                            in recent.indexed) ...[
                                          if (i > 0) const Divider(height: 1),
                                          _RecentH2HRow(match: m),
                                        ],
                                      ],
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PlayerPairBar extends StatelessWidget {
  const _PlayerPairBar({
    required this.cardA,
    required this.cardB,
    required this.colorA,
    required this.colorB,
    required this.onPickA,
    required this.onPickB,
    required this.onSwap,
  });

  final Json? cardA;
  final Json? cardB;
  final Color colorA;
  final Color colorB;
  final VoidCallback onPickA;
  final VoidCallback onPickB;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget slot(Json? card, Color dotColor, VoidCallback onTap) {
      final name = card?.name ?? 'Seç';
      return Expanded(
        child: PressableScale(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                PersonAvatar(
                  name,
                  url: card?['avatar_url'] as String?,
                  size: 38,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        card?.rosterSubtitle ?? 'Oyuncu değiştir',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.secondary),
                      ),
                    ],
                  ),
                ),
                Icon(LucideIcons.chevronDown, size: 16, color: c.secondary),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        slot(cardA, colorA, onPickA),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: IconButton(
            tooltip: 'Oyuncuları yer değiştir',
            onPressed: onSwap,
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 44),
              backgroundColor: c.field,
              side: BorderSide(color: c.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: Icon(LucideIcons.arrowLeftRight, size: 18, color: c.ink),
          ),
        ),
        slot(cardB, colorB, onPickB),
      ],
    );
  }
}

class _TogetherCard extends StatelessWidget {
  const _TogetherCard({required this.together});
  final Json together;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final matches = (together['matches'] as num?)?.toInt() ?? 0;
    final wins = (together['wins'] as num?)?.toInt() ?? 0;
    final draws = (together['draws'] as num?)?.toInt() ?? 0;
    final losses = (together['losses'] as num?)?.toInt() ?? 0;
    final winRate = (together['win_rate'] as num?)?.toDouble() ?? 0;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.users, size: 18, color: c.accent),
              const SizedBox(width: 8),
              const Text(
                'Aynı Takımda',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (matches == 0)
            Text(
              'Henüz aynı takımda maça çıkmadılar.',
              style: TextStyle(color: c.secondary),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: _H2HMetric(label: 'Maç', value: '$matches'),
                ),
                Container(width: 1, height: 34, color: c.line),
                Expanded(
                  child: _H2HMetric(
                    label: 'G - B - M',
                    value: '$wins-$draws-$losses',
                  ),
                ),
                Container(width: 1, height: 34, color: c.line),
                Expanded(
                  child: _H2HMetric(
                    label: 'Kazanma %',
                    value: '%${winRate.round()}',
                    valueColor: winRate >= 50 ? c.success : c.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 7,
                child: Row(
                  children: [
                    if (wins > 0)
                      Expanded(
                        flex: wins,
                        child: ColoredBox(color: c.success),
                      ),
                    if (draws > 0)
                      Expanded(
                        flex: draws,
                        child: ColoredBox(color: c.warning),
                      ),
                    if (losses > 0)
                      Expanded(
                        flex: losses,
                        child: ColoredBox(color: c.danger),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AgainstCard extends StatelessWidget {
  const _AgainstCard({
    required this.against,
    required this.nameA,
    required this.nameB,
    required this.colorA,
    required this.colorB,
  });

  final Json against;
  final String nameA;
  final String nameB;
  final Color colorA;
  final Color colorB;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final matches = (against['matches'] as num?)?.toInt() ?? 0;
    final aWins = (against['a_wins'] as num?)?.toInt() ?? 0;
    final draws = (against['draws'] as num?)?.toInt() ?? 0;
    final bWins = (against['b_wins'] as num?)?.toInt() ?? 0;
    final aGoals = (against['a_goals'] as num?)?.toInt() ?? 0;
    final bGoals = (against['b_goals'] as num?)?.toInt() ?? 0;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.swords, size: 18, color: c.warning),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Karşı Karşıya',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              if (matches > 0) Text('$matches maç', style: detailText(context)),
            ],
          ),
          const SizedBox(height: 14),
          if (matches == 0)
            Text(
              'Henüz rakip olarak karşılaşmadılar.',
              style: TextStyle(color: c.secondary),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: _H2HMetric(
                    label: '${nameA.split(' ').first} galibiyet',
                    value: '$aWins',
                    valueColor: colorA,
                  ),
                ),
                Container(width: 1, height: 34, color: c.line),
                Expanded(
                  child: _H2HMetric(
                    label: 'Berabere',
                    value: '$draws',
                    valueColor: c.warning,
                  ),
                ),
                Container(width: 1, height: 34, color: c.line),
                Expanded(
                  child: _H2HMetric(
                    label: '${nameB.split(' ').first} galibiyet',
                    value: '$bWins',
                    valueColor: colorB,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 7,
                child: Row(
                  children: [
                    if (aWins > 0)
                      Expanded(
                        flex: aWins,
                        child: ColoredBox(color: colorA),
                      ),
                    if (draws > 0)
                      Expanded(
                        flex: draws,
                        child: ColoredBox(color: c.warning),
                      ),
                    if (bWins > 0)
                      Expanded(
                        flex: bWins,
                        child: ColoredBox(color: colorB),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              children: [
                Text('$aGoals', style: board(26, color: colorA)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Karşılıklı maçlarda goller',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: c.secondary),
                  ),
                ),
                const SizedBox(width: 8),
                Text('$bGoals', style: board(26, color: colorB)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _H2HMetric extends StatelessWidget {
  const _H2HMetric({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: board(28, color: valueColor ?? c.ink)),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: c.secondary),
        ),
      ],
    );
  }
}

class _DualSkillCard extends StatelessWidget {
  const _DualSkillCard({
    required this.cardA,
    required this.cardB,
    required this.colorA,
    required this.colorB,
  });

  final Json cardA;
  final Json cardB;
  final Color colorA;
  final Color colorB;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final gkA = cardA.goalkeeper;
    final gkB = cardB.goalkeeper;

    if (gkA && gkB) {
      return Panel(
        child: Text(
          'Kaleciler için 10 üzerinden saha beceri puanı hesaplanmaz.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.secondary),
        ),
      );
    }

    double? read(Json card, String key) {
      if (card.goalkeeper) return null;
      final v = (card[key] as num?)?.toDouble();
      return v != null && v > 0 ? v.clamp(0.0, 10.0) : null;
    }

    final genA = read(cardA, 'overall');
    final genB = read(cardB, 'overall');

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: colorA,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        cardA.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        cardB.name,
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: colorB,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _DualSkillRow(
            label: 'GEN / 10',
            valueA: genA,
            valueB: genB,
            colorA: colorA,
            colorB: colorB,
            emphasize: true,
          ),
          const Divider(height: 22),
          for (final entry in skills.entries) ...[
            _DualSkillRow(
              label: entry.value,
              valueA: read(cardA, entry.key),
              valueB: read(cardB, entry.key),
              colorA: colorA,
              colorB: colorB,
            ),
            if (entry.key != skills.keys.last) const SizedBox(height: 12),
          ],
          if (gkA || gkB) ...[
            const SizedBox(height: 12),
            Text(
              'Kaleci rolündeki oyuncular saha beceri puanı almaz.',
              style: TextStyle(fontSize: 12, color: c.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _DualSkillRow extends StatelessWidget {
  const _DualSkillRow({
    required this.label,
    required this.valueA,
    required this.valueB,
    required this.colorA,
    required this.colorB,
    this.emphasize = false,
  });

  final String label;
  final double? valueA;
  final double? valueB;
  final Color colorA;
  final Color colorB;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final aHigher = valueA != null && valueB != null && valueA! > valueB!;
    final bHigher = valueA != null && valueB != null && valueB! > valueA!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                rating(valueA),
                style: board(
                  emphasize ? 21 : 18,
                  color: valueA == null
                      ? c.muted
                      : aHigher
                      ? colorA
                      : c.ink,
                ),
              ),
            ),
            Expanded(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: emphasize ? 14 : 13,
                  fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
                  color: emphasize ? c.ink : c.secondary,
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                rating(valueB),
                textAlign: TextAlign.right,
                style: board(
                  emphasize ? 21 : 18,
                  color: valueB == null
                      ? c.muted
                      : bHigher
                      ? colorB
                      : c.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: emphasize ? 9 : 7,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: c.pressed),
                      if (valueA != null)
                        FractionallySizedBox(
                          alignment: Alignment.centerRight,
                          widthFactor: (valueA! / 10).clamp(0.0, 1.0),
                          child: ColoredBox(color: colorA),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: emphasize ? 9 : 7,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: c.pressed),
                      if (valueB != null)
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: (valueB! / 10).clamp(0.0, 1.0),
                          child: ColoredBox(color: colorB),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RecentH2HRow extends StatelessWidget {
  const _RecentH2HRow({required this.match});
  final Json match;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final title = (match['title'] as String?) ?? 'Maç';
    final kickoffRaw = match['kickoff_at'] as String?;
    final kickoff = kickoffRaw != null ? DateTime.tryParse(kickoffRaw) : null;
    final dateText = kickoff != null
        ? DateFormat('d MMM y', 'tr_TR').format(turkeyTime(kickoff))
        : '';
    final scoreA = match['score_a'];
    final scoreB = match['score_b'];
    final together = match['mode'] == 'together';
    final aOutcome = match['a_outcome'] as String?;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (dateText.isNotEmpty) ...[
                      Text(dateText, style: detailText(context)),
                      Text(' · ', style: detailText(context)),
                    ],
                    Text(
                      together ? 'Aynı takımda' : 'Rakip',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: together ? c.accent : c.warning,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text('$scoreA - $scoreB', style: board(20, color: c.ink)),
          if (aOutcome != null) ...[
            const SizedBox(width: 10),
            ResultMarks([aOutcome], cellWidth: 24),
          ],
        ],
      ),
    );
  }
}

class _PlayerPickerSheet extends StatefulWidget {
  const _PlayerPickerSheet({
    required this.title,
    required this.players,
    required this.currentId,
  });

  final String title;
  final List<Json> players;
  final String? currentId;

  @override
  State<_PlayerPickerSheet> createState() => _PlayerPickerSheetState();
}

class _PlayerPickerSheetState extends State<_PlayerPickerSheet> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final filtered = widget.players
        .where((p) => matchesSearch(p, _searchCtrl.text))
        .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(widget.title),
        const SizedBox(height: 12),
        PlayerSearch(_searchCtrl, () => setState(() {}), hint: 'Oyuncu ara'),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'Oyuncu bulunamadı.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.secondary),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final p = filtered[i];
                final id = p['member_id'] as String;
                final selected = id == widget.currentId;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: PersonAvatar(
                    p.name,
                    url: p['avatar_url'] as String?,
                    size: 38,
                  ),
                  title: Text(p.name),
                  subtitle: Text(p.rosterSubtitle),
                  trailing: selected
                      ? Icon(LucideIcons.check, size: 18, color: c.accent)
                      : null,
                  onTap: () => Navigator.pop(context, id),
                );
              },
            ),
          ),
      ],
    );
  }
}
