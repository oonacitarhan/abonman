import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, PlatformException;
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'blocks.dart';
import 'theme.dart';
import 'web_helpers.dart';

export 'package:material_ui/material_ui.dart';
export 'package:intl/intl.dart' show DateFormat;
export 'package:lucide_icons_flutter/lucide_icons.dart';

export 'theme.dart';
export 'web_helpers.dart';
export 'illustrations.dart';
export 'visuals.dart';
export 'widgets.dart';

typedef Json = Map<String, dynamic>;
SupabaseClient get db => Supabase.instance.client;
const _webUrl = String.fromEnvironment('WEB_URL');
String? get _configuredWebOrigin =>
    _webUrl.startsWith('https://') || _webUrl.startsWith('http://')
    ? Uri.tryParse(_webUrl)?.origin
    : null;
String get appUrl {
  if (_webUrl.startsWith('https://')) return '${Uri.parse(_webUrl).origin}/';
  return kIsWeb ? '${Uri.base.origin}/' : 'abonman://';
}

({String route, String token})? parseAppLink(Uri link) {
  final raw = link.pathSegments;
  final path = raw.length > 1 && raw.last.isEmpty
      ? raw.sublist(0, raw.length - 1)
      : raw;
  final String route;
  if (link.scheme == 'abonman' && path.length == 1) {
    route = link.host;
  } else if ((link.isScheme('https') || link.isScheme('http')) &&
      path.length == 2 &&
      link.host.isNotEmpty &&
      (link.origin == _configuredWebOrigin ||
          (kIsWeb && link.origin == Uri.base.origin))) {
    route = path.first;
  } else {
    return null;
  }
  final token = path.last;
  if (route == 'davet' && RegExp(r'^[a-zA-Z0-9]{8}$').hasMatch(token)) {
    return (route: route, token: token.toUpperCase());
  }
  if (route == 'mac' &&
      RegExp(r'^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$')
          .hasMatch(token)) {
    return (route: route, token: token);
  }
  return null;
}

DateTime turkeyTime(DateTime utc) => utc.toUtc().add(const Duration(hours: 3));
String playerName(Json member) =>
    member['profiles']?['display_name'] ??
    member['guest_name'] ??
    'Eski oyuncu';

const defaults = <String, dynamic>{
  'players_per_side': 7,
  'default_day': 2,
  'default_time': '21:00',
  'default_venue_id': null,
  'default_gk_quota_enabled': false,
  'default_gk_quota_count': 2,
  'default_signup_lead_hours': 0,
  'late_cancel_hours': 3,
  'lock_cancel_inside_threshold': false,
  'voting_reveal_hours': 24,
  'team_a_name': 'Beyaz',
  'team_a_color': '#F2F6F3',
  'team_b_name': 'Siyah',
  'team_b_color': '#1C2420',
  'mvp_weights': {
    'rating': 1,
    'goal': 1,
    'assist': 0.5,
    'win': 0.5,
    'mvp_vote_share': 2,
  },
  'feature_toggles': {
    'voting': true,
    'assists': true,
    'attribute_cards': true,
    'reliability': true,
    'minigames': true,
    'fee_ledger': false,
  },
};

Json _settings(Json raw) => {
  ...defaults,
  ...raw,
  for (final key in ['mvp_weights', 'feature_toggles'])
    key: <String, dynamic>{...defaults[key], ...?raw[key] as Json?},
};

class Club {
  Club({
    required this.group,
    required this.member,
    required this.profile,
    required this.reload,
  });
  final Json group, member, profile;
  late final Json settings = _settings(
    group['settings'] ?? <String, dynamic>{},
  );
  final Future<void> Function() reload;

  /// The block list this group's pages were loaded with.
  final int blocksRevision = blocks.revision;
  String get id => group['id'];
  String get memberId => member['id'];
  String get name => group['name'];
  bool get isOwner => member['role'] == 'owner';
  bool get needsPlayerSetup => profile['player_setup_complete'] == false;
  bool get isAdmin => isOwner || member['role'] == 'admin';
}

class ClubScope extends InheritedWidget {
  const ClubScope({super.key, required this.club, required super.child});
  final Club club;
  @override
  bool updateShouldNotify(ClubScope oldWidget) => club != oldWidget.club;
}

extension AbonmanContext on BuildContext {
  Club get club => dependOnInheritedWidgetOfExactType<ClubScope>()!.club;
  Club get clubRead => getInheritedWidgetOfExactType<ClubScope>()!.club;
  Palette get c => Palette(Theme.of(this).brightness == Brightness.dark);
}

String errorText(Object error) {
  if (error is FormatException && error.source == null) return error.message;
  if (error is ClientException || error is AuthRetryableFetchException) {
    return 'Bağlantını kontrol edip tekrar dene.';
  }
  if (error is FunctionException &&
      error.details is Map &&
      error.details['error'] is String) {
    return error.details['error'];
  }
  if (error is StorageException) {
    final code = error.statusCode;
    if (code == '413') {
      return 'Seçilen dosya çok büyük. Daha küçük bir fotoğraf dene.';
    }
    if (code == '403') {
      return 'Fotoğraf yüklemek için yetkin yok.';
    }
    return 'Fotoğraf yüklenemedi. Bağlantını kontrol edip tekrar dene.';
  }
  if (error is PlatformException) {
    final code = error.code.toLowerCase();
    final msg = (error.message ?? '').toLowerCase();
    if (code.contains('photo') ||
        code.contains('camera') ||
        code.contains('permission') ||
        msg.contains('permission')) {
      return 'Fotoğraf izni verilmedi. Cihaz ayarlarından izin verebilirsin.';
    }
    return 'Cihaz işlemi tamamlanamadı. Tekrar dene.';
  }
  if (error is AuthException) {
    if (error.statusCode == '429') {
      return 'Çok fazla deneme yaptın. Biraz bekleyip tekrar dene.';
    }
    final status = int.tryParse(error.statusCode ?? '');
    if (status != null && status >= 500) {
      return 'Sunucuya şu an ulaşılamıyor. Biraz sonra tekrar dene.';
    }
    final lower = error.message.toLowerCase();
    if (lower.contains('network') ||
        lower.contains('socket') ||
        lower.contains('failed to fetch') ||
        lower.contains('timeout')) {
      return 'Bağlantını kontrol edip tekrar dene.';
    }
    return 'Kullanıcı adı, e-posta veya şifre hatalı.';
  }
  if (error is PostgrestException) {
    if (error.code == 'P0001') return error.message;
    if (error.code == 'PGRST116') {
      return 'Bu kayıt artık bulunamıyor veya silinmiş.';
    }
    if (error.code == '23505') return 'Bu kayıt zaten var.';
    if (error.code == '42501') return 'Bu işlem için yetkin yok.';
  }
  return 'İşlem tamamlanamadı. Bağlantını kontrol edip tekrar dene.';
}

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<T?> push<T>(BuildContext context, Widget page) =>
    Navigator.push<T>(context, MaterialPageRoute<T>(builder: (_) => page));

Future<T?> sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 280),
        reverseDuration: Duration(milliseconds: 200),
        curve: Cubic(0.32, 0.72, 0, 1),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: child,
          ),
        ),
      ),
    );

Future<bool> confirm(
  BuildContext context,
  String title,
  String detail, {
  String label = 'Onayla',
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: ctx.c.secondary),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(
                    backgroundColor: ctx.c.danger,
                    foregroundColor: ctx.c.dark ? ctx.c.ground : Colors.white,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label),
          ),
        ],
      ),
    ) ??
    false;

Rect? _shareOrigin(BuildContext context) {
  final render = context.findRenderObject();
  if (render is RenderBox && render.hasSize) {
    return render.localToGlobal(Offset.zero) & render.size;
  }
  return null;
}

Future<void> shareText(BuildContext context, String text) async {
  final origin = _shareOrigin(context);
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        mailToFallbackEnabled: !kIsWeb,
        sharePositionOrigin: origin,
      ),
    );
  } catch (_) {
    if (kIsWeb) {
      try {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) toast(context, 'Panoya kopyalandı.');
        return;
      } catch (_) {
        // Clipboard access can be denied by the browser.
      }
    }
    if (context.mounted) toast(context, 'Paylaşım ekranı açılamadı.');
  }
}

String _icsEscape(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll('\n', '\\n')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,');

String _icsStamp(DateTime dt, {bool utc = false}) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}${two(dt.month)}${two(dt.day)}'
      'T${two(dt.hour)}${two(dt.minute)}${two(dt.second)}${utc ? 'Z' : ''}';
}

/// Builds a valid UTF-8 RFC 5545 `.ics` calendar file in Europe/Istanbul time.
String buildIcsCalendar({
  required String uid,
  required String title,
  required DateTime startUtc,
  Duration duration = const Duration(hours: 1),
  String? location,
  String? description,
  String? url,
  Duration? reminder = const Duration(minutes: 60),
}) {
  final startTr = turkeyTime(startUtc);
  final endTr = startTr.add(duration);
  final nowUtc = DateTime.now().toUtc();
  final descParts = <String>[
    if (description != null && description.trim().isNotEmpty)
      description.trim(),
    if (url != null && url.trim().isNotEmpty) url.trim(),
  ];
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Abonman//Hali Saha//TR',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VTIMEZONE',
    'TZID:Europe/Istanbul',
    'BEGIN:STANDARD',
    'DTSTART:19700101T000000',
    'TZOFFSETFROM:+0300',
    'TZOFFSETTO:+0300',
    'TZNAME:TRT',
    'END:STANDARD',
    'END:VTIMEZONE',
    'BEGIN:VEVENT',
    'UID:${_icsEscape(uid)}@abonman',
    'DTSTAMP:${_icsStamp(nowUtc, utc: true)}',
    'DTSTART;TZID=Europe/Istanbul:${_icsStamp(startTr)}',
    'DTEND;TZID=Europe/Istanbul:${_icsStamp(endTr)}',
    'SUMMARY:${_icsEscape(title)}',
    if (location != null && location.trim().isNotEmpty)
      'LOCATION:${_icsEscape(location.trim())}',
    if (descParts.isNotEmpty)
      'DESCRIPTION:${_icsEscape(descParts.join('\n\n'))}',
    if (url != null && url.trim().isNotEmpty) 'URL:${url.trim()}',
    if (reminder != null && reminder.inMinutes > 0) ...[
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'TRIGGER:-PT${reminder.inMinutes}M',
      'DESCRIPTION:${_icsEscape(title)}',
      'END:VALARM',
    ],
    'END:VEVENT',
    'END:VCALENDAR',
    '',
  ];
  return lines.join('\r\n');
}

/// Shares or downloads an `.ics` calendar event on mobile and web.
Future<void> shareIcsCalendar(
  BuildContext context, {
  required String uid,
  required String title,
  required DateTime startUtc,
  Duration duration = const Duration(hours: 1),
  String? location,
  String? description,
  String? url,
  Duration? reminder = const Duration(minutes: 60),
  String filename = 'abonman-mac.ics',
}) async {
  final safeName = filename.endsWith('.ics') ? filename : '$filename.ics';
  final ics = buildIcsCalendar(
    uid: uid,
    title: title,
    startUtc: startUtc,
    duration: duration,
    location: location,
    description: description,
    url: url,
    reminder: reminder,
  );
  final bytes = Uint8List.fromList(utf8.encode(ics));
  if (kIsWeb) {
    final ok = downloadBytesWeb(
      bytes,
      safeName,
      mimeType: 'text/calendar;charset=utf-8',
    );
    if (context.mounted) {
      toast(
        context,
        ok ? 'Takvim dosyası indirildi.' : 'Takvim dosyası indirilemedi.',
      );
    }
    return;
  }
  final origin = _shareOrigin(context);
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(bytes, mimeType: 'text/calendar', name: safeName),
        ],
        subject: title,
        sharePositionOrigin: origin,
      ),
    );
  } catch (_) {
    if (context.mounted) toast(context, 'Takvim dosyası paylaşılamadı.');
  }
}
