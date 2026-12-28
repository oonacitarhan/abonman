import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:abonman/blocks.dart';
import 'package:abonman/core.dart';
import 'package:abonman/locker/locker.dart';
import 'package:abonman/matches/matches.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:share_plus/share_plus.dart';

import 'blocked.dart';
import 'card.dart';
import 'data.dart';
import 'policy.dart' show emailSupport;
import 'shared.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage(
    this.memberId, {
    super.key,
    this.period = activePeriod,
    this.initialName,
    this.onUpdate,
  });
  final String memberId, period;
  final String? initialName;
  final VoidCallback? onUpdate;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

typedef _Details = ({
  Json? card,
  Standings table,
  List<Json> games,
  Json? badges,
  Json? rivalries,
});

class _PlayerPageState extends State<PlayerPage> {
  final _cardKey = GlobalKey();
  late String period = widget.period;
  late String? _playerName = widget.initialName;
  Json? _loadedCard;
  String? _loadedSeasonId;
  bool _hasMore = true;
  bool _capturing = false;
  bool _sharing = false;

  Future<_Details> _load(String group) async {
    final id = widget.memberId;
    final (cards, table, badges) = await (
      fetchCards(group, member: id),
      standings(group, period),
      fetchPlayerBadges(group, id),
    ).wait;
    final (rows, rivalries) = await (
      history(group, id, table.period),
      fetchPlayerRivalries(group, id, table.period),
    ).wait;
    final card = cards.firstOrNull;
    if (mounted) {
      setState(() {
        _loadedCard = card;
        _loadedSeasonId = table.period;
        if (card != null) _playerName = card.name;
        _hasMore = rows.length >= historyBatch;
      });
    }
    return (
      card: card,
      table: table,
      games: rows.toList(),
      badges: badges,
      rivalries: rivalries,
    );
  }

  Rect? _shareOrigin() {
    final render = context.findRenderObject();
    if (render is RenderBox && render.hasSize) {
      return render.localToGlobal(Offset.zero) & render.size;
    }
    return null;
  }

  Future<void> _shareCardPng() async {
    final card = _loadedCard;
    if (_sharing || card == null) return;
    final club = context.clubRead;
    final origin = _shareOrigin();
    setState(() {
      _sharing = true;
      _capturing = true;
    });
    try {
      final Uint8List bytes;
      try {
        await WidgetsBinding.instance.endOfFrame;
        final box =
            _cardKey.currentContext?.findRenderObject()
                as RenderRepaintBoundary?;
        if (box == null || !mounted) return;
        final ratio = (1080 / box.size.width).clamp(2.0, 4.0);
        final image = await box.toImage(pixelRatio: ratio);
        try {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          if (png == null) {
            throw const FormatException('Oyuncu kartı görseli oluşturulamadı.');
          }
          bytes = png.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      } catch (e) {
        if (mounted) toast(context, errorText(e));
        return;
      } finally {
        if (mounted) setState(() => _capturing = false);
      }

      if (!mounted) return;
      const filename = 'abonman-kart.png';
      try {
        if (kIsWeb) {
          var shared = false;
          try {
            final res = await SharePlus.instance.share(
              ShareParams(
                files: [
                  XFile.fromData(bytes, mimeType: 'image/png', name: filename),
                ],
                fileNameOverrides: const [filename],
                mailToFallbackEnabled: false,
              ),
            );
            shared = res.status != ShareResultStatus.unavailable;
          } catch (_) {
            shared = false;
          }
          if (!shared) {
            final ok = downloadBytesWeb(bytes, filename, mimeType: 'image/png');
            if (mounted) {
              toast(
                context,
                ok ? 'Oyuncu kartı indirildi.' : 'Oyuncu kartı indirilemedi.',
              );
            }
          }
        } else {
          await SharePlus.instance.share(
            ShareParams(
              text: '${card.name} · ${club.name}',
              sharePositionOrigin: origin,
              files: [
                XFile.fromData(bytes, mimeType: 'image/png', name: filename),
              ],
              fileNameOverrides: const [filename],
            ),
          );
        }
      } catch (_) {
        if (mounted) toast(context, 'Oyuncu kartı paylaşılamadı.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _capturing = false;
          _sharing = false;
        });
      }
    }
  }

  Future<void> _report(Club club) async {
    final name = _playerName ?? 'Oyuncu';
    if (!await confirm(
      context,
      '$name bildirilsin mi?',
      'Uygunsuz bir ad veya fotoğraf için bize e-posta gönder. Bildirimleri 24 saat içinde inceleriz. Oyuncuyu engelleyerek adını ve fotoğrafını hemen gizleyebilirsin.',
      label: 'E-posta yaz',
    )) {
      return;
    }
    if (!mounted) return;
    await emailSupport(
      context,
      subject: 'Oyuncu bildirimi: $name',
      body:
          'Grup: ${club.name}\nOyuncu: $name\nKayıt: ${widget.memberId}\n\nNe gördün?\n',
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.memberId;
    final club = context.club;
    final c = context.c;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _playerName ?? 'Oyuncu kartı',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_loadedCard != null) ...[
            IconButton(
              tooltip: 'Oyuncu kıyasla',
              onPressed: () => push<void>(
                context,
                H2HPage(
                  initialMemberA: widget.memberId,
                  initialSeasonId: _loadedSeasonId,
                ),
              ),
              icon: const Icon(LucideIcons.gitCompareArrows, size: 20),
            ),
            IconButton(
              tooltip: 'Kartı paylaş',
              onPressed: _sharing ? null : _shareCardPng,
              icon: _sharing
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.ink,
                      ),
                    )
                  : const Icon(LucideIcons.share2, size: 20),
            ),
          ],
          if (id != club.memberId)
            PopupMenuButton<VoidCallback>(
              tooltip: 'Bildir veya engelle',
              icon: const Icon(LucideIcons.ellipsisVertical, size: 20),
              onSelected: (action) => action(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: () => _report(club),
                  child: const Text('Oyuncuyu bildir'),
                ),
                // Guests and former members have no account to block.
                if (_loadedCard?['user_id'] != null)
                  blocks.contains(id)
                      ? PopupMenuItem(
                          value: () => push<void>(
                            this.context,
                            const BlockedPlayersPage(),
                          ),
                          child: const Text('Engeli yönet'),
                        )
                      : PopupMenuItem(
                          value: () => blockPlayer(
                            this.context,
                            id,
                            _playerName ?? 'Oyuncu',
                          ),
                          child: Text(
                            'Oyuncuyu engelle',
                            style: TextStyle(color: c.danger),
                          ),
                        ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: DetailWidth(
          child: GroupData<_Details>(
            load: _load,
            period: period,
            builder: (data, refresh) {
              final card = data.card;
              if (card == null) {
                return EmptyView(
                  'Oyuncu bulunamadı',
                  detail: 'Bu oyuncu artık grupta olmayabilir.',
                  action: TextButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: const Text('Geri dön'),
                  ),
                );
              }
              final table = data.table;
              final stats = table.players
                  .where((p) => p['member_id'] == id)
                  .firstOrNull;
              final pairs = table.duos
                  .where((pair) => pair.hasPlayer(id))
                  .toList();
              final games = data.games;
              final badges = data.badges;
              final rivalries = data.rivalries;
              final showScores = club.enabled('attribute_cards');
              final editAction = club.isAdmin && !_capturing
                  ? () async {
                      final saved = await sheet<bool>(
                        context,
                        RatingsEditor(card),
                      );
                      if (!mounted || saved != true) return;
                      widget.onUpdate?.call();
                      await refresh();
                    }
                  : null;
              final cardWidget = PlayerCard(
                card,
                showScores: showScores,
                edit: editAction,
              );
              return ListView(
                padding: pagePadding,
                physics: listPhysics,
                children: [
                  RepaintBoundary(
                    key: _cardKey,
                    child: _capturing
                        ? _ExportCardFrame(
                            groupName: club.name,
                            child: cardWidget,
                          )
                        : cardWidget,
                  ),
                  if (badges != null) ...[gap, _BadgesStrip(badges)],
                  sectionGap,
                  SectionTitle(
                    'İstatistik',
                    trailing: table.completed > 0
                        ? TextButton.icon(
                            onPressed: () => push<void>(
                              context,
                              SeasonWrappedPage(
                                seasonId: table.period,
                                memberId: widget.memberId,
                              ),
                            ),
                            style: TextButton.styleFrom(
                              foregroundColor: c.accent,
                              minimumSize: const Size(48, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            icon: const Icon(LucideIcons.sparkles, size: 15),
                            label: const Text('Sezon Özeti'),
                          )
                        : null,
                  ),
                  gap,
                  SeasonMenu(table, (next) => setState(() => period = next)),
                  gap,
                  if (stats != null && stats['matches_played'] > 0)
                    _Numbers(stats)
                  else
                    EmptyView(
                      'Bu dönemde oynanmış maç yok',
                      art: EmptyArt.stats,
                      action: table.period == null
                          ? null
                          : TextButton(
                              onPressed: () => setState(() => period = allTime),
                              child: const Text('Tüm zamanları göster'),
                            ),
                    ),
                  if (games.isNotEmpty) ...[
                    sectionGap,
                    const SectionTitle('Maç geçmişi'),
                    for (final game in games) _MatchResult(game, id),
                    if (_hasMore &&
                        stats != null &&
                        games.length < stats['matches_played'])
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: ActionButton(
                          'Önceki maçları göster',
                          secondary: true,
                          onPressed: () async {
                            final page = await history(
                              club.id,
                              id,
                              table.period,
                              offset: games.length,
                            );
                            if (!mounted) return;
                            setState(() {
                              if (page.isNotEmpty) games.addAll(page);
                              if (page.length < historyBatch) _hasMore = false;
                            });
                          },
                        ),
                      ),
                  ],
                  if (rivalries != null &&
                      _RivalriesSection.hasAny(rivalries)) ...[
                    sectionGap,
                    _RivalriesSection(
                      rivalries,
                      memberId: id,
                      seasonId: table.period,
                    ),
                  ],
                  if (pairs.isNotEmpty) ...[
                    sectionGap,
                    const SectionTitle('En iyi ikililer'),
                    Text(
                      'En az iki maç aynı takımda oynayanlar',
                      style: detailText(context),
                    ),
                    for (final duo in pairs.take(5))
                      _Partner(duo, id, table.period ?? allTime),
                  ],
                  if (stats != null &&
                      club.enabled('reliability') &&
                      stats['attendance_rate'] != null) ...[
                    sectionGap,
                    const SectionTitle('Katılım'),
                    gap,
                    Panel(
                      child: _Metrics({
                        'Katılım': '%${rating(stats['attendance_rate'])}',
                        'Geç iptal': stats['late_cancels'],
                        'Gelmedi': stats['no_shows'],
                      }),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ExportCardFrame extends StatelessWidget {
  const _ExportCardFrame({required this.groupName, required this.child});
  final String groupName;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const dark = Palette(true);
    return Theme(
      data: abonmanTheme(Brightness.dark),
      child: Container(
        color: dark.ground,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            child,
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Abonman',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: dark.accent,
                  ),
                ),
                Text(
                  '  ·  ',
                  style: TextStyle(fontSize: 13, color: dark.muted),
                ),
                Flexible(
                  child: Text(
                    groupName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: dark.secondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers(this.stats);
  final Json stats;
  @override
  Widget build(BuildContext context) {
    final club = context.club;
    final c = context.c;
    final scores = (stats['rating_form'] as List).cast<num>();
    final winRate = (stats['win_rate'] as num?)?.toDouble() ?? 0;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FillRing(
                value: winRate / 100,
                size: 88,
                stroke: 7,
                semanticLabel: 'Kazanma oranı yüzde ${rating(winRate)}',
                center: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('%${rating(winRate)}', style: board(24)),
                    Text('kazanma', style: detailText(context)),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('${stats['matches_played']}', style: board(34)),
                        const SizedBox(width: 6),
                        Text('maç', style: detailText(context)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    RecordBar(
                      wins: (stats['wins'] as num?)?.toInt() ?? 0,
                      draws: (stats['draws'] as num?)?.toInt() ?? 0,
                      losses: (stats['losses'] as num?)?.toInt() ?? 0,
                      height: 8,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${stats['wins']} galibiyet · ${stats['draws']} beraberlik · ${stats['losses']} mağlubiyet',
                      style: detailText(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 28),
          _Metrics(
            {
              'Gol': stats['goals'],
              if (club.enabled('assists')) 'Asist': stats['assists'],
              if (club.enabled('voting')) 'MVP': stats['mvps'],
            },
            icons: const {
              'Gol': LucideIcons.target,
              'Asist': LucideIcons.zap,
              'MVP': LucideIcons.trophy,
            },
          ),
          if (stats['recent_form'].isNotEmpty) ...[
            const Divider(height: 28),
            Text('Son maçlar', style: detailText(context)),
            gap,
            ResultMarks(stats['recent_form']),
          ],
          if (club.enabled('voting') && scores.isNotEmpty) ...[
            const Divider(height: 28),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Son puanlar', style: detailText(context)),
                      const SizedBox(height: 4),
                      Text(
                        scores.map(ratingFixed).join('  ·  '),
                        style: detailText(context).copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
                if (scores.length > 1) ...[
                  RatingSparkline(scores, width: 84, height: 36),
                  const SizedBox(width: 12),
                ],
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(ratingFixed(stats['avg_rating']), style: board(30)),
                    Text('/ 10 ort.', style: detailText(context)),
                  ],
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics(this.values, {this.icons = const {}});
  final Json values;
  final Map<String, IconData> icons;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final e in values.entries)
        Expanded(
          child: Column(
            children: [
              if (icons[e.key] != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Icon(
                    icons[e.key],
                    size: 18,
                    color: context.c.secondary,
                  ),
                ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(e.value.toString(), style: board(30)),
              ),
              Text(
                e.key,
                style: detailText(context),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
    ],
  );
}

class _Partner extends StatelessWidget {
  const _Partner(this.duo, this.id, this.period);
  final Json duo;
  final String id, period;
  @override
  Widget build(BuildContext context) {
    final side = duo['member_a_id'] == id ? 'b' : 'a';
    final name = duo['member_${side}_name'] as String;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(name),
      subtitle: Text(
        "${duo['matches_together']} maç · ${duo.record}",
        style: detailText(context),
      ),
      trailing: Text("%${rating(duo['win_rate'])}", style: board(23)),
      onTap: () => push<void>(
        context,
        PlayerPage(duo['member_${side}_id'], initialName: name, period: period),
      ),
    );
  }
}

class _MatchResult extends StatelessWidget {
  const _MatchResult(this.game, this.id);
  final Json game;
  final String id;
  @override
  Widget build(BuildContext context) {
    final result = outcome(game);
    final when = turkeyTime(DateTime.parse(game['kickoff_at']));
    final events = (game['match_goals'] as List).cast<Json>();
    final goals = events.where((g) => g['scorer_member_id'] == id).length;
    final assists = events.where((g) => g['assist_member_id'] == id).length;
    final summary = [
      DateFormat('d MMM y', 'tr_TR').format(when),
      if (goals > 0) '$goals gol',
      if (assists > 0 && context.club.enabled('assists')) '$assists asist',
    ].join(' · ');
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: result == null ? null : ResultMarks([result]),
          title: Text(
            "${game['team_a_name']} – ${game['team_b_name']}",
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(summary, style: detailText(context)),
          trailing: Text(
            "${game['score_a'] ?? '—'} – ${game['score_b'] ?? '—'}",
            style: board(24),
          ),
          onTap: () => push<void>(context, MatchPage(game['id'])),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

IconData _badgeIcon(String? code) => switch (code) {
  'demir_adam' => LucideIcons.shieldCheck,
  'yenilmez' => LucideIcons.flame,
  'hat_trick' => LucideIcons.target,
  'asist_krali' => LucideIcons.zap,
  'sadik_abonman' => LucideIcons.calendarCheck,
  'nobetci_kurtarici' => LucideIcons.shield,
  'yildiz' => LucideIcons.star,
  'kahin' => LucideIcons.eye,
  _ => LucideIcons.award,
};

class _BadgesStrip extends StatelessWidget {
  const _BadgesStrip(this.data);
  final Json data;

  void _openSheet(BuildContext context, {String? highlightCode}) {
    final c = context.c;
    final streaks = (data['streaks'] as Map?)?.cast<String, dynamic>() ?? {};
    final badges = ((data['badges'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final earnedCount = badges.where((b) => b['earned'] == true).length;

    sheet<void>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Rozetler ve seriler',
            trailing: Text(
              '$earnedCount / ${badges.length}',
              style: board(18, color: earnedCount > 0 ? c.accent : c.muted),
            ),
          ),
          gap,
          Row(
            children: [
              Expanded(
                child: _StreakBox(
                  label: 'Galibiyet',
                  current: (streaks['current_win'] as num?)?.toInt() ?? 0,
                  best: (streaks['longest_win'] as num?)?.toInt() ?? 0,
                  accent: c.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StreakBox(
                  label: 'Yenilgisiz',
                  current: (streaks['current_unbeaten'] as num?)?.toInt() ?? 0,
                  best: (streaks['longest_unbeaten'] as num?)?.toInt() ?? 0,
                  accent: c.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StreakBox(
                  label: 'Katılım',
                  current:
                      (streaks['current_attendance'] as num?)?.toInt() ?? 0,
                  best: (streaks['longest_attendance'] as num?)?.toInt() ?? 0,
                  accent: c.info,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (final badge in badges) ...[
            _BadgeDetailRow(badge, highlighted: badge['code'] == highlightCode),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final streaks = (data['streaks'] as Map?)?.cast<String, dynamic>() ?? {};
    final rawBadges = ((data['badges'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final earned = rawBadges.where((b) => b['earned'] == true).toList();
    final locked = rawBadges.where((b) => b['earned'] != true).toList();
    final ordered = [...earned, ...locked];

    final curWin = (streaks['current_win'] as num?)?.toInt() ?? 0;
    final curUnbeaten = (streaks['current_unbeaten'] as num?)?.toInt() ?? 0;
    final curAttendance = (streaks['current_attendance'] as num?)?.toInt() ?? 0;

    if (ordered.isEmpty && curWin < 2 && curAttendance < 3) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Rozetler ve seriler',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.secondary,
                ),
              ),
            ),
            InkWell(
              onTap: () => _openSheet(context),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  '${earned.length}/${ordered.length} kazanıldı',
                  style: detailText(context).copyWith(
                    color: earned.isNotEmpty ? c.accent : c.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ChipStripFade(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(right: 20),
            child: Row(
              children: [
                if (curWin >= 2)
                  _BadgePill(
                    icon: LucideIcons.flame,
                    label: '$curWin maç galibiyet',
                    tint: c.success,
                    active: true,
                    onTap: () => _openSheet(context),
                  ),
                if (curUnbeaten >= 3 && curUnbeaten > curWin)
                  _BadgePill(
                    icon: LucideIcons.shieldCheck,
                    label: '$curUnbeaten yenilgisiz',
                    tint: c.success,
                    active: true,
                    onTap: () => _openSheet(context),
                  ),
                if (curAttendance >= 3)
                  _BadgePill(
                    icon: LucideIcons.calendarCheck,
                    label: '$curAttendance maç seri',
                    tint: c.accent,
                    active: true,
                    onTap: () => _openSheet(context),
                  ),
                for (final badge in ordered)
                  _BadgePill(
                    icon: _badgeIcon(badge['code'] as String?),
                    label: badge['title']?.toString() ?? '',
                    tint:
                        badge['code'] == 'demir_adam' ||
                            badge['code'] == 'yenilmez' ||
                            badge['code'] == 'sadik_abonman'
                        ? c.success
                        : c.accent,
                    active: badge['earned'] == true,
                    onTap: () => _openSheet(
                      context,
                      highlightCode: badge['code'] as String?,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({
    required this.icon,
    required this.label,
    required this.tint,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color tint;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: PressableScale(
        child: Material(
          color: active ? c.tint(tint) : c.field,
          shape: StadiumBorder(
            side: BorderSide(
              color: active ? tint.withValues(alpha: 0.38) : c.line,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: active ? tint : c.muted),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: active ? c.ink : c.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StreakBox extends StatelessWidget {
  const _StreakBox({
    required this.label,
    required this.current,
    required this.best,
    required this.accent,
  });

  final String label;
  final int current;
  final int best;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: c.field,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.line),
      ),
      child: Column(
        children: [
          Text(
            '$current',
            style: board(24, color: current > 0 ? accent : c.muted),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
          Text(
            'Rekor $best',
            style: detailText(context).copyWith(fontSize: 11, color: c.muted),
          ),
        ],
      ),
    );
  }
}

class _BadgeDetailRow extends StatelessWidget {
  const _BadgeDetailRow(this.badge, {required this.highlighted});
  final Json badge;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final earned = badge['earned'] == true;
    final progress = (badge['progress'] as num?)?.toInt() ?? 0;
    final target = ((badge['target'] as num?)?.toInt() ?? 1).clamp(1, 10000);
    final ratio = (progress / target).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: earned ? c.tint(c.success) : c.field,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlighted
              ? c.accent.withValues(alpha: 0.5)
              : earned
              ? c.success.withValues(alpha: 0.35)
              : c.line,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              _badgeIcon(badge['code'] as String?),
              size: 18,
              color: earned ? c.success : c.muted,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        badge['title']?.toString() ?? '',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (earned)
                      Icon(LucideIcons.circleCheck, size: 17, color: c.success)
                    else
                      Text(
                        '$progress / $target',
                        style: board(15, color: c.secondary),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  badge['description']?.toString() ?? '',
                  style: detailText(context),
                ),
                if (!earned) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 5,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: c.pressed),
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: ratio,
                            child: ColoredBox(color: c.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RivalriesSection extends StatelessWidget {
  const _RivalriesSection(
    this.data, {
    required this.memberId,
    required this.seasonId,
  });
  final Json data;
  final String memberId;
  final String? seasonId;

  static bool hasAny(Json data) =>
      data['best_partner'] is Map ||
      data['toughest_rival'] is Map ||
      data['favorite_opponent'] is Map;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final items = <({String title, IconData icon, Color tint, Json player})>[
      if (data['best_partner'] is Map)
        (
          title: 'En Uyumlu Partner',
          icon: LucideIcons.users,
          tint: c.success,
          player: Map<String, dynamic>.from(data['best_partner'] as Map),
        ),
      if (data['toughest_rival'] is Map)
        (
          title: 'Ezeli Rakip',
          icon: LucideIcons.swords,
          tint: c.danger,
          player: Map<String, dynamic>.from(data['toughest_rival'] as Map),
        ),
      if (data['favorite_opponent'] is Map)
        (
          title: 'En Sevdiğin Rakip',
          icon: LucideIcons.trophy,
          tint: c.accent,
          player: Map<String, dynamic>.from(data['favorite_opponent'] as Map),
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Partner ve rakipler'),
        gap,
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _RivalryMicroRow(
            title: items[i].title,
            icon: items[i].icon,
            tint: items[i].tint,
            player: items[i].player,
            memberId: memberId,
            seasonId: seasonId,
          ),
        ],
      ],
    );
  }
}

class _RivalryMicroRow extends StatelessWidget {
  const _RivalryMicroRow({
    required this.title,
    required this.icon,
    required this.tint,
    required this.player,
    required this.memberId,
    required this.seasonId,
  });

  final String title;
  final IconData icon;
  final Color tint;
  final Json player;
  final String memberId;
  final String? seasonId;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final name = player['display_name']?.toString() ?? 'Oyuncu';
    final matches = (player['matches'] as num?)?.toInt() ?? 0;
    final record =
        "${player['wins'] ?? 0}G ${player['draws'] ?? 0}B ${player['losses'] ?? 0}M";
    return Material(
      color: c.field,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: player['member_id'] is String
            ? () => push<void>(
                context,
                H2HPage(
                  initialMemberA: memberId,
                  initialMemberB: player['member_id'] as String,
                  initialSeasonId: seasonId,
                ),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: c.tint(tint),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: tint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.secondary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '$matches maç · $record',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: detailText(context).copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '%${rating(player['win_rate'] as num?)}',
                style: board(20, color: tint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
