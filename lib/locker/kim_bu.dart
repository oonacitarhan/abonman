import 'dart:async';

import 'package:abonman/core.dart';
import 'package:abonman/people/data.dart';
import 'package:abonman/people/shared.dart';
import 'package:flutter/services.dart' show HapticFeedback;

/// Computes the ISO 8601 week key (`YYYY-Www`) in Türkiye time (`UTC+3`).
String currentKimBuPeriodKey([DateTime? nowUtc]) {
  final tr = turkeyTime((nowUtc ?? DateTime.now()).toUtc());
  final date = DateTime.utc(tr.year, tr.month, tr.day);
  // ISO week date: shift to Thursday of the current week to determine ISO week-year.
  final thursday = date.add(Duration(days: DateTime.thursday - date.weekday));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  final week = ((thursday.difference(jan1).inDays) ~/ 7) + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

/// Formats `YYYY-Www` (e.g. `2026-W51`) into `Hafta 51`.
String formatKimBuWeekLabel(String periodKey) {
  final match = RegExp(r'-W(\d{1,2})$').firstMatch(periodKey);
  if (match == null) return periodKey;
  final weekNum = int.tryParse(match.group(1)!) ?? 0;
  return weekNum > 0 ? 'Hafta $weekNum' : periodKey;
}

class KimBuPage extends StatefulWidget {
  const KimBuPage({super.key, this.periodKey});

  final String? periodKey;

  @override
  State<KimBuPage> createState() => _KimBuPageState();
}

typedef _KimBuBundle = ({Json status, List<Json> roster});

class _KimBuPageState extends State<KimBuPage> {
  final _searchCtrl = TextEditingController();
  final _focusNode = FocusNode();

  late final String _periodKey = widget.periodKey ?? currentKimBuPeriodKey();
  Future<_KimBuBundle>? _future;
  String? _loadedGroupId;

  Json? _status;
  List<Json> _roster = const [];
  bool _submitting = false;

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
    _searchCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<_KimBuBundle> _load(String groupId) async {
    final (rawStatus, cards) = await (
      db.rpc(
        'rpc_kim_bu_status',
        params: {'p_group_id': groupId, 'p_period_key': _periodKey},
      ),
      fetchCards(groupId),
    ).wait;
    final status = Map<String, dynamic>.from(rawStatus as Map);
    final sorted = [...cards]
      ..sort((a, b) => comparePlayers(a, b, const ['name']));
    if (mounted) {
      setState(() {
        _status = status;
        _roster = sorted;
      });
    }
    return (status: status, roster: sorted);
  }

  Future<void> _refresh() async {
    final id = _loadedGroupId;
    if (id == null) return;
    final next = _load(id);
    setState(() => _future = next);
    await next.then<void>((_) {}, onError: (Object _) {});
  }

  Future<void> _submitGuess(Json player) async {
    if (_submitting) return;
    final club = context.clubRead;
    final memberId = player['member_id'] as String?;
    if (memberId == null) return;

    unawaited(HapticFeedback.lightImpact());
    setState(() => _submitting = true);
    try {
      final raw = await db.rpc(
        'rpc_kim_bu_guess',
        params: {
          'p_group_id': club.id,
          'p_period_key': _periodKey,
          'p_guess_member_id': memberId,
        },
      );
      final res = Map<String, dynamic>.from(raw as Map);
      _searchCtrl.clear();
      _focusNode.unfocus();
      if (!mounted) return;
      setState(() {
        _status = {...?_status, ...res};
      });
      if (res['finished'] == true) {
        // Refresh full status quietly to update streak and group solve rate.
        unawaited(_refreshStatusOnly(club.id));
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _refreshStatusOnly(String groupId) async {
    try {
      final raw = await db.rpc(
        'rpc_kim_bu_status',
        params: {'p_group_id': groupId, 'p_period_key': _periodKey},
      );
      if (mounted) {
        setState(() => _status = Map<String, dynamic>.from(raw as Map));
      }
    } catch (_) {
      // Non-critical refresh.
    }
  }

  String _shareSymbol(String? clue) => switch (clue) {
    'exact' => '■',
    'close' => '◈',
    'higher' => '▲',
    'lower' => '▼',
    _ => '□',
  };

  Future<void> _shareResult(Json status) async {
    final club = context.clubRead;
    final won = status['won'] == true;
    final attempts = (status['attempts'] as num?)?.toInt() ?? 0;
    final maxAttempts = (status['max_attempts'] as num?)?.toInt() ?? 6;
    final guesses = ((status['guesses'] as List?) ?? const []).cast<Json>();
    final weekLabel = formatKimBuWeekLabel(_periodKey);
    final scoreLabel = won ? '$attempts/$maxAttempts' : 'X/$maxAttempts';

    const keys = [
      'primary_position',
      'dominant_foot',
      'shirt_number',
      'overall',
      'matches_played',
      'recent_form',
    ];
    final gridLines = <String>[
      for (final g in guesses)
        keys
            .map((k) => _shareSymbol((g['clues'] as Map?)?[k] as String?))
            .join(' '),
    ];

    final text = [
      'Abonman · Kim Bu? · $weekLabel · $scoreLabel',
      club.name,
      '',
      ...gridLines,
      '',
      '■ tam  ◈ yakın  ▲ yüksek  ▼ düşük  □ farklı',
      appUrl,
    ].join('\n');

    await shareText(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final weekLabel = formatKimBuWeekLabel(_periodKey);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kim Bu?'),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: c.field,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.line),
                ),
                child: Text(
                  weekLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.secondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_KimBuBundle>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done &&
                _status == null) {
              return const LoadingView(kind: LoadingKind.roster);
            }
            if (snapshot.hasError && _status == null) {
              return LoadError(_refresh);
            }

            final roster = _roster;
            if (roster.length < 3) {
              return DetailWidth(
                child: EmptyView(
                  'Kadro henüz yeterli değil',
                  icon: LucideIcons.users,
                  detail: 'Kim Bu? oynamak için grupta en az 3 aktif oyuncu bulunmalı.',
                  action: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Geri dön'),
                  ),
                ),
              );
            }

            final status = _status ?? snapshot.requireData.status;
            final guesses = ((status['guesses'] as List?) ?? const [])
                .cast<Json>();
            final attempts =
                (status['attempts'] as num?)?.toInt() ?? guesses.length;
            final maxAttempts = (status['max_attempts'] as num?)?.toInt() ?? 6;
            final won = status['won'] == true;
            final finished = status['finished'] == true;
            final streak = (status['streak'] as num?)?.toInt() ?? 0;
            final tried = (status['players_tried'] as num?)?.toInt() ?? 0;
            final solved = (status['players_solved'] as num?)?.toInt() ?? 0;
            final solveRate = (status['solve_rate'] as num?)?.toDouble() ?? 0;
            final target = status['target'] as Json?;

            final guessedIds = {
              for (final g in guesses) g['member_id'] as String?,
            };
            final query = searchKey(_searchCtrl.text);
            final available = roster
                .where((p) => !guessedIds.contains(p['member_id']))
                .where(
                  (p) =>
                      query.isEmpty ||
                      searchKey(
                        '${p.name} @${p['username'] ?? ''} ${p['primary_position'] ?? ''} ${p['shirt_number'] ?? ''}',
                      ).contains(query),
                )
                .toList();

            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: listPhysics,
                padding: pagePadding,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  DetailWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _KimBuMetaStrip(
                          attempts: attempts,
                          maxAttempts: maxAttempts,
                          streak: streak,
                          tried: tried,
                          solved: solved,
                          solveRate: solveRate,
                        ),
                        if (!finished) ...[
                          const SizedBox(height: 16),
                          TextField(
                            controller: _searchCtrl,
                            focusNode: _focusNode,
                            enabled: !_submitting,
                            autocorrect: false,
                            textInputAction: TextInputAction.search,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(
                                LucideIcons.search,
                                size: 19,
                              ),
                              hintText: 'Takım arkadaşını ara ve tahmin et',
                              suffixIcon: _searchCtrl.text.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Aramayı temizle',
                                      icon: const Icon(LucideIcons.x, size: 18),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() {});
                                      },
                                    )
                                  : _submitting
                                  ? Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: c.accent,
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (available.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                'Aramana uygun oyuncu bulunamadı.',
                                style: TextStyle(color: c.secondary),
                              ),
                            )
                          else
                            Panel(
                              padding: EdgeInsets.zero,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final (i, player)
                                      in available.take(6).indexed) ...[
                                    if (i > 0) const Divider(height: 1),
                                    InkWell(
                                      onTap: _submitting
                                          ? null
                                          : () => _submitGuess(player),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        child: Row(
                                          children: [
                                            PersonAvatar(
                                              player.name,
                                              url: player['avatar_url'],
                                              size: 36,
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    player.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      fontSize: 15,
                                                    ),
                                                  ),
                                                  Text(
                                                    player.rosterSubtitle,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: detailText(context),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              'Tahmin et',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: c.accent,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (available.length > 6)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                '${available.length} oyuncu arasından arama yapabilirsin.',
                                style: TextStyle(fontSize: 12, color: c.muted),
                              ),
                            ),
                        ],
                        if (finished && target != null) ...[
                          const SizedBox(height: 16),
                          _TargetRevealCard(
                            target: target,
                            won: won,
                            attempts: attempts,
                            maxAttempts: maxAttempts,
                            onShare: () => _shareResult(status),
                          ),
                        ],
                        const SizedBox(height: 20),
                        const _GridHeader(),
                        const SizedBox(height: 8),
                        if (guesses.isEmpty)
                          Panel(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 22,
                            ),
                            child: Text(
                              'İlk tahminini gönder — mevki, ayak, forma no, GEN puanı, maç sayısı ve son 3 maç formu ipucu verir.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: c.secondary),
                            ),
                          )
                        else
                          for (final (i, g) in guesses.indexed) ...[
                            if (i > 0) const SizedBox(height: 10),
                            _GuessRow(guess: g),
                          ],
                        if (!finished && guesses.length < maxAttempts) ...[
                          for (
                            int slot = guesses.length;
                            slot < maxAttempts;
                            slot++
                          ) ...[
                            const SizedBox(height: 8),
                            _EmptyAttemptRow(index: slot + 1),
                          ],
                        ],
                        const SizedBox(height: 18),
                        const _ClueLegend(),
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

class _KimBuMetaStrip extends StatelessWidget {
  const _KimBuMetaStrip({
    required this.attempts,
    required this.maxAttempts,
    required this.streak,
    required this.tried,
    required this.solved,
    required this.solveRate,
  });

  final int attempts;
  final int maxAttempts;
  final int streak;
  final int tried;
  final int solved;
  final double solveRate;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: _StatPill(
              label: 'Tahmin',
              value: '$attempts / $maxAttempts',
              valueColor: c.ink,
            ),
          ),
          Container(width: 1, height: 32, color: c.line),
          Expanded(
            child: _StatPill(
              label: 'Serin',
              value: '$streak',
              valueColor: streak > 0 ? c.accent : c.ink,
            ),
          ),
          Container(width: 1, height: 32, color: c.line),
          Expanded(
            child: _StatPill(
              label: 'Grup çözümü',
              value: tried > 0 ? '%${solveRate.round()}' : '—',
              sub: tried > 0 ? '$solved/$tried' : null,
              valueColor: c.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.valueColor,
    this.sub,
  });

  final String label;
  final String value;
  final String? sub;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: c.secondary)),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value, style: board(22, color: valueColor)),
            if (sub != null) ...[
              const SizedBox(width: 4),
              Text(sub!, style: TextStyle(fontSize: 12, color: c.muted)),
            ],
          ],
        ),
      ],
    );
  }
}

class _GridHeader extends StatelessWidget {
  const _GridHeader();

  static const _cols = ['Mevki', 'Ayak', 'No', 'GEN', 'Maç', 'Form'];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        for (final (i, label) in _cols.indexed) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.secondary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _GuessRow extends StatelessWidget {
  const _GuessRow({required this.guess});

  final Json guess;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final name = (guess['display_name'] as String?) ?? 'Oyuncu';
    final avatar = guess['avatar_url'] as String?;
    final values =
        (guess['values'] as Map?)?.cast<String, dynamic>() ?? const {};
    final clues = (guess['clues'] as Map?)?.cast<String, dynamic>() ?? const {};

    final pos = (values['primary_position'] as String?) ?? '—';
    final footRaw = (values['dominant_foot'] as String?) ?? '—';
    final foot = footRaw == 'İkisi' ? 'İki' : footRaw;
    final shirt = values['shirt_number'];
    final shirtText = shirt != null ? '#$shirt' : '—';
    final overall = values['overall'] as num?;
    final overallText = overall != null && overall > 0 ? rating(overall) : '—';
    final matches = (values['matches_played'] as num?)?.toInt() ?? 0;
    final formList =
        (values['recent_form'] as List?)?.cast<String>() ?? const [];
    final formText = formList.isEmpty ? '—' : formList.join();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            children: [
              PersonAvatar(name, url: avatar, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _ClueCell(
                value: pos,
                clue: clues['primary_position'] as String?,
                label: 'Mevki',
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _ClueCell(
                value: foot,
                clue: clues['dominant_foot'] as String?,
                label: 'Ayak',
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _ClueCell(
                value: shirtText,
                clue: clues['shirt_number'] as String?,
                label: 'Forma no',
                numeric: true,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _ClueCell(
                value: overallText,
                clue: clues['overall'] as String?,
                label: 'GEN puanı',
                numeric: true,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _ClueCell(
                value: '$matches',
                clue: clues['matches_played'] as String?,
                label: 'Maç sayısı',
                numeric: true,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _ClueCell(
                value: formText,
                clue: clues['recent_form'] as String?,
                label: 'Son 3 maç formu',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ClueCell extends StatelessWidget {
  const _ClueCell({
    required this.value,
    required this.clue,
    required this.label,
    this.numeric = false,
  });

  final String value;
  final String? clue;
  final String label;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final Color bg;
    final Color border;
    final Color fg;
    IconData? arrow;
    String semanticState;

    switch (clue) {
      case 'exact':
        bg = c.success.withValues(alpha: c.dark ? 0.2 : 0.14);
        border = c.success.withValues(alpha: 0.55);
        fg = c.success;
        semanticState = 'tam isabet';
      case 'close':
        bg = c.warning.withValues(alpha: c.dark ? 0.2 : 0.14);
        border = c.warning.withValues(alpha: 0.55);
        fg = c.warning;
        semanticState = 'yakın';
      case 'higher':
        bg = c.field;
        border = c.line;
        fg = c.ink;
        arrow = LucideIcons.arrowUp;
        semanticState = 'hedef daha yüksek';
      case 'lower':
        bg = c.field;
        border = c.line;
        fg = c.ink;
        arrow = LucideIcons.arrowDown;
        semanticState = 'hedef daha düşük';
      default:
        bg = c.field;
        border = c.line;
        fg = c.secondary;
        semanticState = 'farklı';
    }

    return Semantics(
      label: '$label: $value, $semanticState',
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: border),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: numeric
                      ? board(17, color: fg)
                      : TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                ),
                if (arrow != null) ...[
                  const SizedBox(width: 2),
                  Icon(arrow, size: 12, color: c.warning),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyAttemptRow extends StatelessWidget {
  const _EmptyAttemptRow({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        for (int i = 0; i < 6; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.line),
              ),
              child: i == 0
                  ? Center(
                      child: Text(
                        '$index',
                        style: TextStyle(fontSize: 12, color: c.muted),
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ],
    );
  }
}

class _TargetRevealCard extends StatelessWidget {
  const _TargetRevealCard({
    required this.target,
    required this.won,
    required this.attempts,
    required this.maxAttempts,
    required this.onShare,
  });

  final Json target;
  final bool won;
  final int attempts;
  final int maxAttempts;
  final Future<void> Function() onShare;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final name = (target['display_name'] as String?) ?? 'Oyuncu';
    final posCode = (target['primary_position'] as String?) ?? 'ORT';
    final posLabel = positions[posCode] ?? posCode;
    final foot = (target['dominant_foot'] as String?) ?? 'Sağ';
    final shirt = target['shirt_number'];
    final overall = target['overall'] as num?;
    final matches = (target['matches_played'] as num?)?.toInt() ?? 0;
    final form = (target['recent_form'] as List?) ?? const [];

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                won ? LucideIcons.check : LucideIcons.circleAlert,
                size: 20,
                color: won ? c.success : c.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  won
                      ? 'Tebrikler! $attempts/$maxAttempts denemede bildin.'
                      : 'Tahmin hakkın doldu — aranan oyuncu:',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: won ? c.success : c.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Row(
            children: [
              PersonAvatar(name, url: target['avatar_url'], size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (shirt != null) '#$shirt',
                        posLabel,
                        foot == 'İkisi' ? 'İki ayak' : '$foot ayak',
                        '$matches maç',
                      ].join(' · '),
                      style: detailText(context),
                    ),
                    if (form.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      ResultMarks(form),
                    ],
                  ],
                ),
              ),
              if (overall != null && overall > 0) ...[
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(rating(overall), style: board(30, color: c.accent)),
                    Text(
                      'GEN / 10',
                      style: TextStyle(fontSize: 11, color: c.secondary),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          ActionButton(
            "WhatsApp'ta Paylaş",
            icon: LucideIcons.share2,
            onPressed: onShare,
          ),
        ],
      ),
    );
  }
}

class _ClueLegend extends StatelessWidget {
  const _ClueLegend();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget item(Color dot, String text, {IconData? icon}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          Icon(icon, size: 13, color: dot)
        else
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: dot,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 12, color: c.secondary)),
      ],
    );

    return Wrap(
      spacing: 14,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        item(c.success, 'Tam isabet'),
        item(c.warning, 'Yakın'),
        item(c.warning, 'Hedef daha yüksek', icon: LucideIcons.arrowUp),
        item(c.warning, 'Hedef daha düşük', icon: LucideIcons.arrowDown),
        item(c.muted, 'Farklı'),
      ],
    );
  }
}
