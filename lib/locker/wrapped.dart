import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:abonman/core.dart';
import 'package:abonman/people/data.dart';
import 'package:abonman/people/shared.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:share_plus/share_plus.dart';

class SeasonWrappedPage extends StatefulWidget {
  const SeasonWrappedPage({super.key, this.seasonId, this.memberId});

  final String? seasonId;
  final String? memberId;

  @override
  State<SeasonWrappedPage> createState() => _SeasonWrappedPageState();
}

typedef _WrappedBundle = ({Json wrapped, Json? card, List<Json> seasons});

class _SeasonWrappedPageState extends State<SeasonWrappedPage> {
  final _pageController = PageController();
  final _slideKeys = List<GlobalKey>.generate(5, (_) => GlobalKey());

  Future<_WrappedBundle>? _future;
  String? _loadedGroupId;
  String? _selectedSeasonId;
  int _pageIndex = 0;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _selectedSeasonId = widget.seasonId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final groupId = context.club.id;
    if (_loadedGroupId != groupId) {
      _loadedGroupId = groupId;
      _future = _load(groupId, _selectedSeasonId);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<_WrappedBundle> _load(String groupId, String? seasonId) async {
    final club = context.clubRead;
    final targetMember = widget.memberId ?? club.memberId;

    final (wrappedRaw, cards, seasonsRaw) = await (
      db.rpc(
        'rpc_get_season_wrapped',
        params: {
          'p_group_id': groupId,
          'p_season_id': seasonId,
          'p_member_id': targetMember,
        },
      ),
      fetchCards(groupId, member: targetMember),
      db
          .from('seasons')
          .select('id,name,is_active,start_date')
          .eq('group_id', groupId)
          .order('is_active', ascending: false)
          .order('start_date', ascending: false),
    ).wait;

    return (
      wrapped: Map<String, dynamic>.from(wrappedRaw as Map),
      card: cards.firstOrNull,
      seasons: (seasonsRaw as List).cast<Json>(),
    );
  }

  void _selectSeason(String? nextId) {
    if (nextId == _selectedSeasonId || _loadedGroupId == null) return;
    setState(() {
      _selectedSeasonId = nextId;
      _pageIndex = 0;
      _future = _load(_loadedGroupId!, nextId);
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
  }

  Future<void> _retry() async {
    final id = _loadedGroupId;
    if (id == null) return;
    final next = _load(id, _selectedSeasonId);
    setState(() => _future = next);
    await next.then<void>((_) {}, onError: (Object _) {});
  }

  void _goTo(int index) {
    if (index < 0 || index >= 5 || !_pageController.hasClients) return;
    unawaited(HapticFeedback.selectionClick());
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _pageController.jumpToPage(index);
    } else {
      unawaited(
        _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 280),
          curve: const Cubic(0.23, 1, 0.32, 1),
        ),
      );
    }
  }

  Rect? _shareOrigin() {
    final render = context.findRenderObject();
    if (render is RenderBox && render.hasSize) {
      return render.localToGlobal(Offset.zero) & render.size;
    }
    return null;
  }

  Future<void> _shareCurrentSlidePng(String seasonName) async {
    if (_sharing) return;
    final club = context.clubRead;
    final origin = _shareOrigin();
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final box =
          _slideKeys[_pageIndex].currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (box == null || !mounted) return;
      final ratio = (1080 / box.size.width).clamp(2.0, 4.0);
      final image = await box.toImage(pixelRatio: ratio);
      final Uint8List bytes;
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) {
          throw const FormatException('Sezon özeti görseli oluşturulamadı.');
        }
        bytes = png.buffer.asUint8List();
      } finally {
        image.dispose();
      }

      if (!mounted) return;
      final filename = 'abonman-sezon-ozeti-${_pageIndex + 1}.png';
      if (kIsWeb) {
        var shared = false;
        try {
          final res = await SharePlus.instance.share(
            ShareParams(
              files: [
                XFile.fromData(bytes, mimeType: 'image/png', name: filename),
              ],
              fileNameOverrides: [filename],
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
              ok ? 'Sezon özeti kartı indirildi.' : 'Kart indirilemedi.',
            );
          }
        }
      } else {
        await SharePlus.instance.share(
          ShareParams(
            text: '${club.name} · $seasonName · Abonman',
            sharePositionOrigin: origin,
            files: [
              XFile.fromData(bytes, mimeType: 'image/png', name: filename),
            ],
            fileNameOverrides: [filename],
          ),
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = context.club;
    final assistsEnabled = club.enabled('assists');

    return Scaffold(
      appBar: AppBar(title: const Text('Sezon Özeti')),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_WrappedBundle>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LoadingView(kind: LoadingKind.general);
            }
            if (snapshot.hasError) return LoadError(_retry);

            final data = snapshot.requireData;
            final wrapped = data.wrapped;
            final groupSummary =
                (wrapped['group_summary'] as Map?)?.cast<String, dynamic>() ??
                const <String, dynamic>{};
            final personal =
                (wrapped['personal'] as Map?)?.cast<String, dynamic>() ??
                const <String, dynamic>{};
            final seasonName =
                (wrapped['season_name'] as String?) ?? 'Tüm Zamanlar';
            final totalMatches =
                (groupSummary['total_matches'] as num?)?.toInt() ?? 0;

            if (totalMatches == 0) {
              return DetailWidth(
                child: Column(
                  children: [
                    if (data.seasons.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: _SeasonSelectField(
                          seasons: data.seasons,
                          selectedId: _selectedSeasonId,
                          onChanged: _selectSeason,
                        ),
                      ),
                    Expanded(
                      child: EmptyView(
                        'Bu dönemde henüz tamamlanan maç yok',
                        icon: LucideIcons.calendarDays,
                        detail: 'Grupta tamamlanan maçlar biriktikçe sezon özetin burada hazırlanır.',
                      ),
                    ),
                  ],
                ),
              );
            }

            final slides = <Widget>[
              _SlidePulse(
                groupName: club.name,
                seasonName: seasonName,
                summary: groupSummary,
              ),
              _SlidePersonal(
                groupName: club.name,
                seasonName: seasonName,
                personal: personal,
                card: data.card,
                assistsEnabled: assistsEnabled,
              ),
              _SlideHighlights(
                groupName: club.name,
                seasonName: seasonName,
                personal: personal,
              ),
              _SlideLeaders(
                groupName: club.name,
                seasonName: seasonName,
                summary: groupSummary,
                assistsEnabled: assistsEnabled,
              ),
              _SlideSummaryPoster(
                groupName: club.name,
                seasonName: seasonName,
                summary: groupSummary,
                personal: personal,
                card: data.card,
                assistsEnabled: assistsEnabled,
              ),
            ];

            final reduce = MediaQuery.disableAnimationsOf(context);

            return DetailWidth(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (data.seasons.isNotEmpty) ...[
                      _SeasonSelectField(
                        seasons: data.seasons,
                        selectedId: _selectedSeasonId,
                        onChanged: _selectSeason,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Expanded(
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: slides.length,
                        onPageChanged: (i) => setState(() => _pageIndex = i),
                        itemBuilder: (context, index) => Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: RepaintBoundary(
                              key: _slideKeys[index],
                              child: slides[index],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Önceki kart',
                          onPressed: _pageIndex > 0
                              ? () => _goTo(_pageIndex - 1)
                              : null,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            backgroundColor: c.field,
                            side: BorderSide(color: c.line),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(LucideIcons.chevronLeft, size: 19),
                        ),
                        const SizedBox(width: 14),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int i = 0; i < slides.length; i++)
                              GestureDetector(
                                onTap: () => _goTo(i),
                                child: AnimatedContainer(
                                  duration: reduce
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  height: 8,
                                  width: i == _pageIndex ? 24 : 8,
                                  decoration: BoxDecoration(
                                    color: i == _pageIndex
                                        ? c.accent
                                        : c.strong,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 14),
                        IconButton(
                          tooltip: 'Sonraki kart',
                          onPressed: _pageIndex < slides.length - 1
                              ? () => _goTo(_pageIndex + 1)
                              : null,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            backgroundColor: c.field,
                            side: BorderSide(color: c.line),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(LucideIcons.chevronRight, size: 19),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ActionButton(
                      'Kartı Paylaş (PNG)',
                      icon: LucideIcons.share2,
                      loading: _sharing,
                      onPressed: () => _shareCurrentSlidePng(seasonName),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SeasonSelectField extends StatelessWidget {
  const _SeasonSelectField({
    required this.seasons,
    required this.selectedId,
    required this.onChanged,
  });

  final List<Json> seasons;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String?>(
    key: ValueKey(selectedId),
    initialValue: selectedId,
    icon: const Icon(LucideIcons.chevronDown, size: 18),
    decoration: const InputDecoration(
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      prefixIcon: Icon(LucideIcons.calendarDays, size: 17),
    ),
    isExpanded: true,
    items: [
      const DropdownMenuItem<String?>(value: null, child: Text('Tüm Zamanlar')),
      for (final s in seasons)
        DropdownMenuItem<String?>(
          value: s['id'] as String,
          child: Text(
            "${s['name']}${s['is_active'] == true ? ' · Aktif' : ''}",
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: onChanged,
  );
}

/// Shared Night Floodlight poster container for consistent 1080px PNG export.
class _PosterFrame extends StatelessWidget {
  const _PosterFrame({
    required this.groupName,
    required this.seasonName,
    required this.title,
    required this.stepIndex,
    required this.child,
  });

  final String groupName;
  final String seasonName;
  final String title;
  final int stepIndex;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Wrapped posters always use the signature Night Floodlight dark palette for crisp PNG sharing.
    const p = Palette(true);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 480, minHeight: 440),
      decoration: BoxDecoration(
        color: p.ground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.strong),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: _PosterPitchPainter(p.line),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$groupName · $seasonName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.secondary,
                      ),
                    ),
                  ),
                  Text('0$stepIndex / 05', style: board(15, color: p.muted)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                  height: 1.12,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 18),
              child,
              const SizedBox(height: 20),
              Divider(height: 1, color: p.line),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: p.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('ABONMAN', style: board(15, color: p.secondary)),
                  const Spacer(),
                  Text(
                    seasonName,
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterPitchPainter extends CustomPainter {
  const _PosterPitchPainter(this.lineColor);
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    // Subtle stadium floodlight pitch geometry: center circle + halfway line.
    canvas.drawLine(
      Offset(0, size.height * 0.52),
      Offset(size.width, size.height * 0.52),
      paint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.88, size.height * 0.14),
      size.width * 0.24,
      paint,
    );
  }

  @override
  bool shouldRepaint(_PosterPitchPainter old) => old.lineColor != lineColor;
}

class _SlidePulse extends StatelessWidget {
  const _SlidePulse({
    required this.groupName,
    required this.seasonName,
    required this.summary,
  });

  final String groupName;
  final String seasonName;
  final Json summary;

  @override
  Widget build(BuildContext context) {
    const p = Palette(true);
    final matches = (summary['total_matches'] as num?)?.toInt() ?? 0;
    final goals = (summary['total_goals'] as num?)?.toInt() ?? 0;
    final avgGoals = (summary['avg_goals_per_match'] as num?)?.toDouble() ?? 0;

    return _PosterFrame(
      groupName: groupName,
      seasonName: seasonName,
      title: 'Sezonun Nabzı',
      stepIndex: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$matches', style: board(68, color: p.accent)),
                const SizedBox(height: 2),
                Text(
                  'Tamamlanan maç',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _PosterStatBox(value: '$goals', label: 'Toplam gol'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PosterStatBox(
                  value: rating(avgGoals),
                  label: 'Maç başı gol',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SlidePersonal extends StatelessWidget {
  const _SlidePersonal({
    required this.groupName,
    required this.seasonName,
    required this.personal,
    required this.card,
    required this.assistsEnabled,
  });

  final String groupName;
  final String seasonName;
  final Json personal;
  final Json? card;
  final bool assistsEnabled;

  @override
  Widget build(BuildContext context) {
    const p = Palette(true);
    final name =
        (personal['display_name'] as String?) ?? card?.name ?? 'Oyuncu';
    final avatar =
        (personal['avatar_url'] as String?) ?? (card?['avatar_url'] as String?);
    final played = (personal['matches_played'] as num?)?.toInt() ?? 0;
    final wins = (personal['wins'] as num?)?.toInt() ?? 0;
    final draws = (personal['draws'] as num?)?.toInt() ?? 0;
    final losses = (personal['losses'] as num?)?.toInt() ?? 0;
    final goals = (personal['goals'] as num?)?.toInt() ?? 0;
    final assists = (personal['assists'] as num?)?.toInt() ?? 0;
    final mvps = (personal['mvps'] as num?)?.toInt() ?? 0;
    final overall =
        (card?['overall'] as num?) ?? (personal['avg_rating'] as num?);
    final genText = overall != null && overall > 0 ? rating(overall) : '—';

    return _PosterFrame(
      groupName: groupName,
      seasonName: seasonName,
      title: 'Senin Sezonun',
      stepIndex: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PersonAvatar(name, url: avatar, size: 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$played maç · ${wins}G ${draws}B ${losses}M',
                      style: TextStyle(
                        fontSize: 14,
                        color: p.secondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(genText, style: board(34, color: p.accent)),
                  Text(
                    'GEN / 10',
                    style: TextStyle(fontSize: 11, color: p.secondary),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _PosterStatBox(value: '$goals', label: 'Gol'),
              ),
              if (assistsEnabled) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _PosterStatBox(value: '$assists', label: 'Asist'),
                ),
              ],
              const SizedBox(width: 10),
              Expanded(
                child: _PosterStatBox(
                  value: '$mvps',
                  label: 'MVP',
                  accent: mvps > 0,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SlideHighlights extends StatelessWidget {
  const _SlideHighlights({
    required this.groupName,
    required this.seasonName,
    required this.personal,
  });

  final String groupName;
  final String seasonName;
  final Json personal;

  @override
  Widget build(BuildContext context) {
    const p = Palette(true);
    final bestMatch = (personal['best_match'] as Map?)?.cast<String, dynamic>();
    final partner = (personal['best_partner'] as Map?)?.cast<String, dynamic>();
    final rival = (personal['toughest_rival'] as Map?)?.cast<String, dynamic>();

    String matchDate(String? raw) {
      final dt = raw != null ? DateTime.tryParse(raw) : null;
      return dt == null
          ? ''
          : DateFormat('d MMM', 'tr_TR').format(turkeyTime(dt));
    }

    return _PosterFrame(
      groupName: groupName,
      seasonName: seasonName,
      title: 'En İyi Performansın',
      stepIndex: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.line),
            ),
            child: bestMatch == null
                ? Text(
                    'Oylamayla açıklanan maç puanın henüz yok.',
                    style: TextStyle(color: p.secondary),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'En yüksek puanlı maç',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.secondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              (bestMatch['title'] as String?) ?? 'Maç',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                matchDate(bestMatch['kickoff_at'] as String?),
                                if (bestMatch['score_a'] != null &&
                                    bestMatch['score_b'] != null)
                                  '${bestMatch['score_a']} - ${bestMatch['score_b']}',
                              ].where((s) => s.isNotEmpty).join(' · '),
                              style: TextStyle(
                                fontSize: 13,
                                color: p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            rating(bestMatch['avg_rating'] as num?),
                            style: board(34, color: p.accent),
                          ),
                          Text(
                            '/ 10',
                            style: TextStyle(fontSize: 12, color: p.secondary),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          _HighlightPairRow(
            icon: LucideIcons.users,
            iconColor: p.success,
            label: 'En uyumlu partner',
            row: partner,
            detailBuilder: (r) =>
                '${r['matches']} maç · %${((r['win_rate'] as num?) ?? 0).round()} galibiyet',
            emptyText: 'Aynı takımda en az 2 maç gerekli.',
          ),
          const SizedBox(height: 10),
          _HighlightPairRow(
            icon: LucideIcons.swords,
            iconColor: p.warning,
            label: 'En zorlu rakip',
            row: rival,
            detailBuilder: (r) =>
                '${r['matches']} maç · ${r['wins']}G ${r['draws']}B ${r['losses']}M',
            emptyText: 'Rakip olarak en az 2 maç gerekli.',
          ),
        ],
      ),
    );
  }
}

class _HighlightPairRow extends StatelessWidget {
  const _HighlightPairRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.row,
    required this.detailBuilder,
    required this.emptyText,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final Json? row;
  final String Function(Json r) detailBuilder;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    const p = Palette(true);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.line),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.secondary,
                  ),
                ),
                const SizedBox(height: 3),
                if (row == null)
                  Text(
                    emptyText,
                    style: TextStyle(color: p.muted, fontSize: 14),
                  )
                else ...[
                  Text(
                    (row!['display_name'] as String?) ?? 'Oyuncu',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  Text(
                    detailBuilder(row!),
                    style: TextStyle(
                      fontSize: 13,
                      color: p.secondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (row != null)
            PersonAvatar(
              (row!['display_name'] as String?) ?? 'Oyuncu',
              url: row!['avatar_url'] as String?,
              size: 38,
            ),
        ],
      ),
    );
  }
}

class _SlideLeaders extends StatelessWidget {
  const _SlideLeaders({
    required this.groupName,
    required this.seasonName,
    required this.summary,
    required this.assistsEnabled,
  });

  final String groupName;
  final String seasonName;
  final Json summary;
  final bool assistsEnabled;

  @override
  Widget build(BuildContext context) {
    const p = Palette(true);
    final entries = <({String title, Json? row, String Function(Json) stat})>[
      (
        title: 'Gol Kralı',
        row: (summary['top_scorer'] as Map?)?.cast<String, dynamic>(),
        stat: (r) => '${r['goals'] ?? 0} gol',
      ),
      if (assistsEnabled)
        (
          title: 'Asist Kralı',
          row: (summary['top_assister'] as Map?)?.cast<String, dynamic>(),
          stat: (r) => '${r['assists'] ?? 0} asist',
        ),
      (
        title: 'MVP Lideri',
        row: (summary['top_mvp'] as Map?)?.cast<String, dynamic>(),
        stat: (r) => '${r['mvps'] ?? 0} MVP',
      ),
      (
        title: 'Demir Adam',
        row: (summary['iron_man'] as Map?)?.cast<String, dynamic>(),
        stat: (r) => '${r['matches_played'] ?? 0} maç',
      ),
      (
        title: 'En Yüksek Puan',
        row: (summary['best_rated'] as Map?)?.cast<String, dynamic>(),
        stat: (r) => '${rating(r['avg_rating'] as num?)} / 10',
      ),
    ];

    return _PosterFrame(
      groupName: groupName,
      seasonName: seasonName,
      title: 'Grubun Zirveleri',
      stepIndex: 4,
      child: Container(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.line),
        ),
        child: Column(
          children: [
            for (final (i, item) in entries.indexed) ...[
              if (i > 0) Divider(height: 1, color: p.line),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.secondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.row != null
                                ? ((item.row!['display_name'] as String?) ??
                                      'Oyuncu')
                                : 'Henüz yok',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: item.row != null ? p.ink : p.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (item.row != null)
                      Text(
                        item.stat(item.row!),
                        style: board(20, color: i == 0 ? p.accent : p.ink),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SlideSummaryPoster extends StatelessWidget {
  const _SlideSummaryPoster({
    required this.groupName,
    required this.seasonName,
    required this.summary,
    required this.personal,
    required this.card,
    required this.assistsEnabled,
  });

  final String groupName;
  final String seasonName;
  final Json summary;
  final Json personal;
  final Json? card;
  final bool assistsEnabled;

  @override
  Widget build(BuildContext context) {
    const p = Palette(true);
    final name =
        (personal['display_name'] as String?) ?? card?.name ?? 'Oyuncu';
    final avatar =
        (personal['avatar_url'] as String?) ?? (card?['avatar_url'] as String?);
    final played = (personal['matches_played'] as num?)?.toInt() ?? 0;
    final wins = (personal['wins'] as num?)?.toInt() ?? 0;
    final draws = (personal['draws'] as num?)?.toInt() ?? 0;
    final losses = (personal['losses'] as num?)?.toInt() ?? 0;
    final goals = (personal['goals'] as num?)?.toInt() ?? 0;
    final assists = (personal['assists'] as num?)?.toInt() ?? 0;
    final mvps = (personal['mvps'] as num?)?.toInt() ?? 0;
    final overall =
        (card?['overall'] as num?) ?? (personal['avg_rating'] as num?);
    final genText = overall != null && overall > 0 ? rating(overall) : '—';
    final partner = (personal['best_partner'] as Map?)?.cast<String, dynamic>();
    final totalMatches = (summary['total_matches'] as num?)?.toInt() ?? 0;
    final totalGoals = (summary['total_goals'] as num?)?.toInt() ?? 0;

    return _PosterFrame(
      groupName: groupName,
      seasonName: seasonName,
      title: 'Özet Kartı',
      stepIndex: 5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.line),
            ),
            child: Row(
              children: [
                PersonAvatar(name, url: avatar, size: 50),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                      Text(
                        '$played maç · ${wins}G ${draws}B ${losses}M',
                        style: TextStyle(fontSize: 13, color: p.secondary),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(genText, style: board(30, color: p.accent)),
                    Text(
                      'GEN / 10',
                      style: TextStyle(fontSize: 11, color: p.secondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _PosterStatBox(value: '$goals', label: 'Gol'),
              ),
              if (assistsEnabled) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _PosterStatBox(value: '$assists', label: 'Asist'),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: _PosterStatBox(
                  value: '$mvps',
                  label: 'MVP',
                  accent: mvps > 0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: p.field,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    partner != null
                        ? 'En iyi partner: ${partner['display_name']}'
                        : 'Grup toplamı: $totalMatches maç · $totalGoals gol',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                ),
                if (partner != null)
                  Text(
                    '%${((partner['win_rate'] as num?) ?? 0).round()}',
                    style: board(17, color: p.accent),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterStatBox extends StatelessWidget {
  const _PosterStatBox({
    required this.value,
    required this.label,
    this.accent = false,
  });

  final String value;
  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    const p = Palette(true);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: board(32, color: accent ? p.accent : p.ink)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 13, color: p.secondary)),
        ],
      ),
    );
  }
}
