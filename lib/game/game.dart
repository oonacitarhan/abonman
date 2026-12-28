import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:abonman/core.dart' hide Split;
import 'package:abonman/matches/missions.dart' show MatchMissionsRevealCard;
import 'package:abonman/people/card.dart' show RatingsEditor;
import 'package:abonman/people/data.dart'
    show Features, fetchCards, fetchRosterForm;
import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:share_plus/share_plus.dart';

import 'balance.dart';

part 'teams.dart';
part 'pitch.dart';
part 'post_game.dart';
part 'totals.dart';
part 'ballot.dart';
part 'draft.dart';
part 'predictions.dart';
part 'live_score.dart';

const _sides = ['A', 'B'];
const _gap = SizedBox(height: 12);
const _section = SizedBox(height: 24);
const _pad = EdgeInsets.fromLTRB(16, 16, 16, 32);
const _maxContentWidth = 720.0;

String _name(Json row) =>
    playerName(row['group_members'] ?? <String, dynamic>{});
String _number(num value, [int digits = 1]) =>
    value.toStringAsFixed(digits).replaceFirst('.', ',');
String _team(Json match, String side) =>
    match['team_${side.toLowerCase()}_name'] as String? ??
    (side == 'A' ? 'A Takımı' : 'B Takımı');
Color _color(String? hex) => parseKitColor(hex);
Color _contrast(Color color) => kitInk(color);

String? _venueName(Json match) {
  final name = (match['venues']?['name'] as String?)?.trim();
  return name != null && name.isNotEmpty ? name : null;
}

String _matchDateLabel(Json match) {
  final raw = match['kickoff_at'] as String?;
  if (raw == null) return '';
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return '';
  return DateFormat('d MMM · HH:mm', 'tr_TR').format(turkeyTime(parsed));
}

Widget _constrainWidth(Widget child) => Align(
  alignment: Alignment.topCenter,
  heightFactor: 1,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: _maxContentWidth),
    child: child,
  ),
);

class _TeamName extends StatelessWidget {
  const _TeamName(this.side, this.match);
  final String side;
  final Json match;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = _color(match['team_${side.toLowerCase()}_color'] as String?);
    final ring = needsKitRing(color, c.dark);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: ring ? (c.dark ? c.secondary : c.strong) : c.strong,
              width: ring ? 1.5 : 1,
            ),
          ),
          child: const SizedBox.square(dimension: 13),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            _team(match, side),
            style: const TextStyle(fontWeight: FontWeight.w700),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _TeamPill extends StatelessWidget {
  const _TeamPill(this.side, this.match);
  final String side;
  final Json match;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = _color(match['team_${side.toLowerCase()}_color'] as String?);
    final ring = needsKitRing(color, c.dark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: ring
              ? (c.dark ? c.secondary : c.strong)
              : color.withValues(alpha: 0.25),
          width: ring ? 1.5 : 1,
        ),
      ),
      child: Text(
        _team(match, side),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: _contrast(color),
        ),
      ),
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard(this.match, this.child, this.capture, {this.footer});
  final Json match;
  final Widget child;
  final GlobalKey capture;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final date = _matchDateLabel(match);
    return RepaintBoundary(
      key: capture,
      child: ColoredBox(
        color: c.ground,
        child: Panel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      match['title'],
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      date,
                      style: TextStyle(
                        color: c.secondary,
                        fontSize: 15,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              child,
              if (footer != null && footer!.isNotEmpty) ...[
                Divider(height: 1, color: c.line),
                Container(
                  width: double.infinity,
                  color: c.field,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Text(
                    footer!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.secondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareCard extends StatelessWidget {
  const _ShareCard(
    this.capture,
    this.message,
    this.id, {
    this.filename = 'abonman-kadro.png',
  });
  final GlobalKey capture;
  final String message;
  final String id;
  final String filename;

  Future<void> send(BuildContext context) async {
    final result = await sheet<String>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(LucideIcons.image),
            title: const Text('Görsel olarak paylaş'),
            onTap: () => Navigator.pop(context, 'image'),
          ),
          ListTile(
            leading: const Icon(LucideIcons.messageCircle),
            title: const Text('Metin olarak paylaş'),
            onTap: () => Navigator.pop(context, 'text'),
          ),
        ],
      ),
    );
    if (!context.mounted || result == null) return;
    final link = '${appUrl}mac/$id';
    final caption = '$message\n$link';
    if (result == 'text') {
      await shareText(context, caption);
      return;
    }
    await WidgetsBinding.instance.endOfFrame;
    final box =
        capture.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null || !context.mounted) return;
    final image = await box.toImage(pixelRatio: 1080 / box.size.width);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) {
        throw const FormatException(
          'Görsel oluşturulamadı. Metin olarak paylaşmayı dene.',
        );
      }
      if (!context.mounted) return;
      final bytes = png.buffer.asUint8List();
      final render = context.findRenderObject();
      final origin = render is RenderBox && render.hasSize
          ? render.localToGlobal(Offset.zero) & render.size
          : null;
      try {
        await SharePlus.instance.share(
          ShareParams(
            text: caption,
            sharePositionOrigin: origin,
            files: [XFile.fromData(bytes, mimeType: 'image/png')],
            fileNameOverrides: [filename],
          ),
        );
      } catch (_) {
        if (kIsWeb) {
          final ok = downloadBytesWeb(bytes, filename, mimeType: 'image/png');
          if (context.mounted) {
            toast(
              context,
              ok
                  ? 'Görsel indirildi.'
                  : 'Görsel indirilemedi. Metin olarak paylaşmayı dene.',
            );
          }
          return;
        }
        rethrow;
      }
    } finally {
      image.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => ActionButton(
    'Paylaş',
    icon: LucideIcons.share2,
    secondary: true,
    onPressed: () => send(context),
  );
}
