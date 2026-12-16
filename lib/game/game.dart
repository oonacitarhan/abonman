import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:abonman/core.dart' hide Split;
import 'package:abonman/people/data.dart' show Features, fetchRosterForm;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:share_plus/share_plus.dart';

import 'balance.dart';

part 'teams.dart';
part 'pitch.dart';
part 'post_game.dart';
part 'totals.dart';
part 'ballot.dart';

const _sides = ['A', 'B'];
const _gap = SizedBox(height: 12);
const _section = SizedBox(height: 24);
const _pad = EdgeInsets.fromLTRB(16, 16, 16, 32);

String _name(Json row) =>
    playerName(row['group_members'] ?? <String, dynamic>{});
String _number(num value, [int digits = 1]) =>
    value.toStringAsFixed(digits).replaceFirst('.', ',');
String _team(Json match, String side) =>
    match['team_${side.toLowerCase()}_name'];
Color _color(String hex) =>
    Color(int.parse(hex.replaceFirst('#', 'ff'), radix: 16));
Color _contrast(Color color) =>
    color.computeLuminance() > .179 ? Colors.black : Colors.white;

class _TeamName extends StatelessWidget {
  const _TeamName(this.side, this.match);
  final String side;
  final Json match;
  @override
  Widget build(BuildContext context) {
    final color = _color(match['team_${side.toLowerCase()}_color']);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(color: context.c.strong),
          ),
          child: const SizedBox.square(dimension: 12),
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

class _MatchCard extends StatelessWidget {
  const _MatchCard(this.match, this.child, this.capture);
  final Json match;
  final Widget child;
  final GlobalKey capture;

  @override
  Widget build(BuildContext context) {
    final at = turkeyTime(DateTime.parse(match['kickoff_at']));
    return RepaintBoundary(
      key: capture,
      child: ColoredBox(
        color: context.c.ground,
        child: Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        match['title'],
                        style: const TextStyle(fontWeight: FontWeight.w600),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      DateFormat('d MMM · HH:mm', 'tr_TR').format(at),
                      style: TextStyle(
                        color: context.c.secondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareCard extends StatelessWidget {
  const _ShareCard(this.capture, this.message, this.id);
  final GlobalKey capture;
  final String message;
  final String id;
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
    if (result == 'text') {
      await shareText(context, '$message\n$link');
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
      final anchor = context.findRenderObject() as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          text: link,
          sharePositionOrigin: anchor.localToGlobal(Offset.zero) & anchor.size,
          files: [
            XFile.fromData(png.buffer.asUint8List(), mimeType: 'image/png'),
          ],
          fileNameOverrides: ['abonman-$id.png'],
        ),
      );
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
