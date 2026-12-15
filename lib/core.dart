import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'theme.dart';

export 'package:material_ui/material_ui.dart';
export 'package:intl/intl.dart' show DateFormat;
export 'package:lucide_icons_flutter/lucide_icons.dart';

export 'theme.dart';
export 'widgets.dart';

typedef Json = Map<String, dynamic>;
SupabaseClient get db => Supabase.instance.client;
const _webUrl = String.fromEnvironment('WEB_URL');
String get appUrl {
  if (_webUrl.startsWith('https://')) return '${Uri.parse(_webUrl).origin}/';
  return kIsWeb ? '${Uri.base.origin}/' : 'abonman://';
}

({String route, String token})? parseAppLink(Uri link) {
  final path = link.pathSegments;
  final String route;
  if (link.scheme == 'abonman' && path.length == 1) {
    route = link.host;
  } else if ((link.isScheme('https') || link.isScheme('http')) &&
      path.length == 2 &&
      link.host.isNotEmpty &&
      (link.origin == _webUrl || (kIsWeb && link.origin == Uri.base.origin))) {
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
  Club get club => getInheritedWidgetOfExactType<ClubScope>()!.club;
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
  if (error is AuthException) {
    if (error.statusCode == '429') {
      return 'Çok fazla deneme yaptın. Biraz bekleyip tekrar dene.';
    }
    return 'Kullanıcı adı, e-posta veya şifre hatalı.';
  }
  if (error is PostgrestException) {
    if (error.code == 'P0001') return error.message;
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
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(
                    backgroundColor: ctx.c.danger,
                    foregroundColor: Colors.white,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label),
          ),
        ],
      ),
    ) ??
    false;

Future<void> shareText(BuildContext context, String text) async {
  final box = context.findRenderObject() as RenderBox;
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        mailToFallbackEnabled: !kIsWeb,
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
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
