import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/matches/fixture.dart';
import 'package:abonman/matches/matches.dart';
import 'package:abonman/people/people.dart';
import 'package:abonman/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FlutterAuthClientOptions, Supabase;

import 'screenshots.dart';

const _names = [
  ('Emre Kaya', 'ORT', 'member'),
  ('Barış Yılmaz', 'FOR', 'admin'),
  ('Hakan Demir', 'DEF', 'member'),
  ('Yusuf Gür', 'KL', 'member'),
  ('Arda Öz', 'FOR', 'member'),
  ('İlker Uslu', 'ORT', 'owner'),
  ('Serhat Arı', 'DEF', 'member'),
  ('Mert Güneş', 'ORT', 'member'),
];

Json _player(int i) {
  final (name, position, role) = _names[i];
  const forms = [
    ['G', 'G', 'B'],
    ['G', 'M', 'G'],
    ['B', 'G', 'G'],
    ['M', 'M', 'B'],
    ['G', 'G', 'G'],
    ['M', 'G', 'M'],
    ['B', 'B', 'G'],
    <String>[],
  ];
  final wins = 9 - i, draws = 2 + i % 3, losses = 1 + i % 4;
  final played = wins + draws + losses;
  return {
    'member_id': 'm$i',
    'user_id': 'u$i',
    'display_name': name,
    'primary_position': position,
    'positions': [
      position,
      if (position != 'KL')
        ...['ORT', 'FOR', 'DEF'].where((p) => p != position).take(1),
    ],
    'shirt_number': 5 + i * 3,
    'role': role,
    'is_guest': false,
    'matches_played': played,
    'wins': wins,
    'draws': draws,
    'losses': losses,
    'win_rate': (wins * 100 / played).round(),
    'goals': 14 - i * 2,
    'assists': 6 - i % 4,
    'mvps': i < 3 ? 3 - i : 0,
    'avg_rating': position == 'KL' ? null : 8.2 - i * .35,
    'rating_form': [7.1 + i * .1, 7.8 - i * .2, 8.4 - i * .3],
    'recent_form': forms[i],
    'attendance_rate': 96 - i * 7,
    'late_cancels': i % 3,
    'no_shows': i > 5 ? 1 : 0,
    'current_win_streak': i == 4 ? 4 : 0,
    'current_attendance_streak': i == 0 ? 8 : 0,
  };
}

void main() {
  final club = Club(
    group: {'id': 'group', 'name': 'Çarşamba Ekibi'},
    member: {'id': 'm0', 'role': 'member', 'user_id': 'u0'},
    profile: _player(0),
    reload: () async {},
  );
  Widget page(Widget child, Brightness brightness) => Preferences(
    groups: [club.group],
    select: (_) async {},
    refresh: club.reload,
    afterDeparture: (_) async {},
    theme: (_) {},
    child: ClubScope(
      club: club,
      child: RepaintBoundary(
        key: const ValueKey('screen'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('tr', 'TR'),
          supportedLocales: const [Locale('tr', 'TR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: abonmanTheme(brightness),
          home: Scaffold(body: child),
        ),
      ),
    ),
  );

  setUpAll(() async {
    await loadTestFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        persistSession: false,
      ),
      httpClient: MockClient((req) async {
        final players = [for (var i = 0; i < _names.length; i++) _player(i)];
        final Object data = switch (req.url.pathSegments.last) {
          'rpc_get_roster_form' => players,
          'rpc_get_leaderboard' => {
            'completed_matches_count': 12,
            'players': players,
            'duos': [],
          },
          'seasons' => [
            {'id': 'season', 'name': 'Kış Ligi', 'is_active': true},
          ],
          _ => throw StateError('Unexpected request ${req.url}'),
        };
        return Response.bytes(
          utf8.encode(jsonEncode(data)),
          200,
          request: req,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });
  tearDownAll(() async => Supabase.instance.dispose());

  for (final brightness in Brightness.values) {
    testWidgets('Kadro on a phone in $brightness', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(page(const RosterPage(), brightness));
      await tester.pumpAndSettle();
      expect(find.text('Emre Kaya · Sen'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await shot(tester, 'kadro-${brightness.name}');
    });
  }

  for (final (label, tab) in [
    ('genel', 'Genel'),
    ('gol', 'Gol katkısı'),
    ('puan', 'Puanlar'),
    ('katilim', 'Katılım'),
  ]) {
    testWidgets('İstatistik $label on a phone', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(page(const StatsPage(), Brightness.dark));
      await tester.pumpAndSettle();
      final choice = find.widgetWithText(ChoiceChip, tab);
      expect(choice.hitTestable(), findsOneWidget);
      if (tab != 'Genel') {
        await tester.tap(choice);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<ChoiceChip>(choice).selected, isTrue);
      expect(tester.takeException(), isNull);
      await shot(tester, 'istatistik-$label');
    });
  }

  testWidgets('Match detail squad on a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final regs = [
      for (var i = 0; i < _names.length; i++)
        {
          'member_id': 'm$i',
          'status': i < 7 ? 'main' : 'waitlist',
          'queue_order': i,
          'waitlist_position': i < 7 ? null : 1,
          'slot_type': _names[i].$2 == 'KL' ? 'gk' : 'outfield',
          'team': i < 7 ? (i.isEven ? 'A' : 'B') : null,
          'group_members': {
            'is_guest': false,
            'profiles': {
              'display_name': _names[i].$1,
              'primary_position': _names[i].$2,
            },
          },
        },
    ];
    final fixture = Fixture({
      'id': 'x',
      'title': 'Çarşamba maçı #18',
      'status': 'open',
      'team_a_name': 'Beyaz',
      'team_b_name': 'Siyah',
      'team_a_color': '#F2F6F3',
      'team_b_color': '#1C2420',
      'players_per_side': 4,
      'signup_opens_at': '2024-01-01T11:00:00Z',
      'kickoff_at': DateTime.utc(2032, 12, 15, 18, 30).toIso8601String(),
      'venues': {'name': 'Bostancı Spor Parkı'},
      'match_activity_log': [],
      'match_registrations': regs,
    });
    await tester.pumpWidget(
      page(MatchRoster(fixture, refresh: () async {}), Brightness.dark),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await shot(tester, 'mac-detay');
  });
}
