import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/people/people.dart';
import 'package:abonman/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FlutterAuthClientOptions, Supabase;

import 'screenshots.dart';

// A complete PostgREST response shape, including the nested match join.
const player = <String, dynamic>{
  'id': 'user',
  'display_name': 'İlker Özdemir',
  'member_id': '17',
  'user_id': 'user',
  'username': 'ilker',
  'primary_position': 'ORT',
  'positions': ['ORT', 'FOR'],
  'shirt_number': 17,
  'dominant_foot': 'Sağ',
  'role': 'member',
  'is_guest': false,
  'overall': 4.44,
  'vote_count': 22,
  'pace': 4.5,
  'shooting': 5,
  'passing': 4.22,
  'defending': 3.78,
  'physical': 4.7,
  'avg_rating': 4.1,
  'mvps': 1,
  'rating_form': [4.1],
  'recent_form': ['G'],
  'matches_played': 1,
  'assists': 0,
  'goals': 1,
  'wins': 1,
  'draws': 0,
  'losses': 0,
  'win_rate': 100,
  'attendance_rate': 100,
  'late_cancels': 0,
  'no_shows': 0,
};

void main() {
  final requests = <Uri>[];
  final bodies = <Json>[];
  var reloads = 0;
  final club = Club(
    group: {'id': 'group', 'name': 'Salı Ekibi'},
    member: {'id': '17', 'role': 'member', 'user_id': 'user'},
    profile: player,
    reload: () async {
      reloads++;
    },
  );
  Widget page(Widget child) => Preferences(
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
          theme: abonmanTheme(Brightness.dark),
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
        requests.add(req.url);
        if (req.body.isNotEmpty) {
          bodies.add(jsonDecode(utf8.decode(req.bodyBytes)) as Json);
        }
        final Object data = switch (req.url.pathSegments.last) {
          'rpc_get_roster_form' => [
            {
              ...player,
              'recent_form': ['G', 'B', 'M'],
              'avg_rating': 3.75,
            },
            {
              'member_id': '19',
              'display_name': 'Yeni Oyuncu',
              'positions': ['KL'],
              'is_guest': true,
              'recent_form': [],
              'avg_rating': null,
            },
          ],
          'rpc_get_field_cards' => [player],
          'rpc_get_leaderboard' => {
            'completed_matches_count': 1,
            'players': [player],
            'duos': [],
          },
          'seasons' => [
            {'id': 'season', 'name': 'Kış Ligi', 'is_active': true},
          ],
          'matches' => [
            {
              'id': 'match',
              'kickoff_at': '2026-02-01T18:00:00Z',
              'team_a_name': 'Beyaz',
              'team_b_name': 'Siyah',
              'score_a': 4,
              'score_b': 3,
              'match_registrations': [
                {'team': 'A'},
              ],
              'match_goals': [
                {'scorer_member_id': '17', 'assist_member_id': null},
              ],
            },
          ],
          'profiles' => {'id': 'user'},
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

  testWidgets(
    'Search by secondary position, inspect player and see season stats',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(page(const RosterPage()));
      await tester.pumpAndSettle();
      expect(bodies.last, {'p_group_id': 'group'});
      expect(find.text('Son 3 maç'), findsOneWidget);
      for (final text in ['G', 'B', 'M', '3,75', 'Maç yok', '—']) {
        expect(find.text(text), findsOneWidget);
      }
      for (final text in ['4,44', '22 oy', 'Genel puan']) {
        expect(find.text(text), findsNothing);
      }
      expect(
        tester.getCenter(find.text('G')).dx,
        lessThan(tester.getCenter(find.text('M')).dx),
      );
      await tester.enterText(find.byType(TextField), 'forvet');
      await tester.pumpAndSettle();
      await tester.tap(find.text('İlker Özdemir · Sen'));
      await tester.pumpAndSettle();
      expect(find.text('22 maç oyu'), findsOneWidget);
      expect(find.text('Kalecilik'), findsNothing);
      await shot(tester, 'people_dark');
      expect(find.text('Başlangıç puanlarını düzenle'), findsNothing);
      expect(
        bodies,
        contains(equals({'p_group_id': 'group', 'p_season_id': 'season'})),
      );
      final history = requests
          .firstWhere((url) => url.path.endsWith('/matches'))
          .queryParameters;
      expect(history['group_id'], 'eq.group');
      expect(history['match_registrations.member_id'], 'eq.17');
      expect(history['season_id'], 'eq.season');
      await tester.scrollUntilVisible(
        find.text('Beyaz – Siyah'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('1 gol'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.pumpWidget(page(const StatsPage()));
      await tester.pumpAndSettle();
      expect(find.text('İlker Özdemir'), findsOneWidget);
      await tester.tap(find.text('Gol katkısı'));
      await tester.pumpAndSettle();
      expect(find.text('1 maç · 1 gol · 0 asist'), findsOneWidget);
      await tester.tap(find.text('Kış Ligi · Aktif').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tüm zamanlar').last);
      await tester.pumpAndSettle();
      expect(bodies.last, {'p_group_id': 'group', 'p_season_id': null});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Roster form fits a narrow screen with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      page(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.4)),
            child: const RosterPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3,75'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Profile validates usernames and keeps the first position primary',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(page(const ProfilePage()));
      await tester.pumpAndSettle();
      expect(find.text('Yönetim paneli'), findsNothing);
      await tester.tap(find.text('Düzenle'));
      await tester.pumpAndSettle();
      final handle = find.byType(TextFormField).at(1);
      final submit = find.text('Değişiklikleri kaydet');
      await tester.enterText(handle, 'x');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.textContaining('3–32 karakter'), findsOneWidget);
      await tester.enterText(handle, 'Ilker_17');
      await tester.tap(find.text('Orta saha'));
      await tester.pumpAndSettle();
      expect(find.text('Ana mevki · Forvet'), findsOneWidget);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(bodies.last['username'], 'ilker_17');
      expect(bodies.last['positions'], ['FOR']);
      expect(reloads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('New players choose positions and foot and can add a photo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final before = reloads;
    await tester.pumpWidget(page(const PlayerSetupPage(player)));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final target = find.text(text);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text('Kullanıcı adı'), findsNothing);
    const submit = 'Profili tamamla';
    await tap(submit);
    expect(find.text('En az bir mevki seç.'), findsOneWidget);
    await tap('Forvet');
    await tap('Defans');
    await tap(submit);
    expect(find.text('Baskın ayağını seç.'), findsOneWidget);
    await tap('Sol');
    await tester.enterText(find.byType(TextFormField), '0');
    await tap(submit);
    expect(find.text('1–99 arasında bir numara seç.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '9');
    await tap('Fotoğraf ekle');
    expect(find.text('Fotoğraf seç'), findsOneWidget);
    // ActionButton keeps a progress indicator running while the source sheet is up.
    await tester.tap(find.text('Fotoğraf seç'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Fotoğraf kaynağı'), findsOneWidget);
    expect(find.text('Galeri'), findsOneWidget);
    expect(find.text('Kamera'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ana mevki · Forvet'), findsOneWidget);
    await tap(submit);
    expect(bodies.last, {
      'player_setup_complete': true,
      'positions': ['FOR', 'DEF'],
      'dominant_foot': 'Sol',
      'shirt_number': 9,
    });
    expect(reloads, before + 1);
    expect(tester.takeException(), isNull);
  });
}
