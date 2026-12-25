import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/game/balance.dart';
import 'package:abonman/game/game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'screenshots.dart';

/// Realistic names so the captured screens can double as store screenshots.
const _names = [
  'Emre Kaya',
  'Barış Yılmaz',
  'Hakan Demir',
  'Mert Aydın',
  'Cem Şahin',
  'Onur Çelik',
  'Burak Koç',
  'Kerem Arslan',
  'Tolga Doğan',
  'Serkan Kılıç',
  'Ufuk Polat',
  'Deniz Kurt',
  'Volkan Aksoy',
  'Selim Erdem',
  'Arda Güneş',
  'Kaan Özkan',
  'Yiğit Tan',
  'Ozan Er',
  'Batu Ateş',
  'Efe Yalçın',
];
String nm(int i) => _names[i % _names.length];

List<Footballer> players(int count) => List.generate(count, (i) {
  final rating = (i % 10 + 1).toDouble();
  return Footballer(
    '$i',
    'member$i',
    'Oyuncu $i',
    i < 2 ? 'KL' : ['DEF', 'ORT', 'FOR'][i % 3],
    rating,
    List.filled(skills.length, rating),
  );
});
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    '3v3 to 15v15, odd and even draws preserve the squad and split keepers',
    () {
      for (final n in [6, 9, 14, 16, 23, 30]) {
        final squad = players(n);
        final alternatives = draws(squad);
        final keys = <String>{};
        expect(alternatives, isNotEmpty);
        for (final split in alternatives) {
          expect((split.a.length - split.b.length).abs(), lessThanOrEqualTo(1));
          expect(split.a.where((p) => p.keeper), hasLength(1));
          expect(split.b.where((p) => p.keeper), hasLength(1));
          expect({...split.a, ...split.b}, squad.toSet());
          expect(keys.add(split.a.map((p) => p.id).join(',')), isTrue);
          final slots = {
            ...formation(split.a, 'A'),
            ...formation(split.b, 'B'),
          };
          expect(slots.values.toSet(), hasLength(n));
          for (final slot in slots.values) {
            expect(slot.x, inInclusiveRange(0, 100));
            expect(slot.y, slot.team == 'A' ? lessThan(50) : greaterThan(50));
          }
        }
      }
    },
  );
  test('goalkeepers affect allocation but never field averages or form', () {
    final squad = players(6);
    final a = squad.sublist(2, 4), b = squad.sublist(4, 6);
    expect(evaluate([squad[0], ...a], [squad[1], ...b]), evaluate(a, b));
    final keeper = Footballer.fromCard(
      {'id': 'k', 'member_id': 'g', 'slot_type': 'gk'},
      {'primary_position': 'ORT', 'avg_rating': 9, 'overall': 8, 'pace': 8},
      'Cem',
    );
    expect(keeper.recentAverage, isNull);
    expect(keeper.stars, isEmpty);
  });

  test('the first draw is deterministic and matches the best 3v3 split', () {
    final squad = players(6);
    final result = draws(squad).first;
    final best = evaluate(result.a, result.b).cost;
    expect(draws(squad.reversed.toList()).first.a, orderedEquals(result.a));
    for (int i = 2; i < 6; i++) {
      for (int j = i + 1; j < 6; j++) {
        final a = [squad.first, squad[i], squad[j]];
        final b = squad.where((p) => !a.contains(p)).toList();
        expect(best, lessThanOrEqualTo(evaluate(a, b).cost + .001));
      }
    }
  });
  test(
    'recent form separates in-form players with identical career scores',
    () {
      final squad = List.generate(
        6,
        (i) => Footballer(
          'r$i',
          'm$i',
          'Oyuncu $i',
          'ORT',
          6,
          List.filled(skills.length, 6.0),
          recentAverage: i < 2 ? 9 : 3,
        ),
      );
      final uneven = evaluate(squad.take(3).toList(), squad.skip(3).toList());
      expect(uneven.cost, closeTo(42 * .4 * 4, .001));
      expect(uneven.fairness, lessThan(100));
      final draw = draws(squad).first;
      for (final team in [draw.a, draw.b]) {
        expect(team.where((p) => p.recentAverage == 9), hasLength(1));
      }
      expect(evaluate(draw.a, draw.b).fairness, 100);
    },
  );

  test('players without form keep their skill rating and opposing gaps do not cancel', () {
    Footballer make(String id, double overall, [double? form]) => Footballer(
      id,
      id,
      id,
      'DEF',
      overall,
      List.filled(skills.length, 6.0),
      recentAverage: form,
    );
    final unknown = make('a', 8);
    expect(evaluate([unknown], [make('b', 8, 8)]).fairness, 100);
    expect(evaluate([unknown], [make('b', 7)]).cost, 42 + 14);
    expect(evaluate([make('a', 8, 4)], [make('b', 4, 8)]).cost, (42 + 14) * 4);
  });
  test(
    'slot takes precedence over profile and missing cards have zero stars',
    () {
      final keeper = Footballer.fromCard(
        {'id': 'r', 'member_id': 'm', 'slot_type': 'gk'},
        {'primary_position': 'DEF'},
        'Ali',
      );
      expect(keeper.keeper, isTrue);
      expect(keeper.stars, isEmpty);
      expect(formation([keeper], 'B')['r']!.y, 90);
    },
  );

  final match = <String, dynamic>{
    'id': 'match',
    'group_id': 'group',
    'title': 'Salı maçı',
    'players_per_side': 7,
    'kickoff_at': '2026-12-03T18:00:00Z',
    'status': 'teams_ready',
    'team_a_name': 'Beyaz',
    'team_a_color': '#F2F6F3',
    'team_b_name': 'Siyah',
    'team_b_color': '#1C2420',
  };
  final roster = List<Json>.generate(
    14,
    (i) => {
      'id': 'r$i',
      'member_id': 'm$i',
      'status': 'main',
      'team': i.isEven ? 'A' : 'B',
      'slot_type': i < 2 ? 'gk' : 'outfield',
      'group_members': {
        'profiles': {'display_name': nm(i)},
      },
    },
  );
  Json? sent;
  List<Json> formRows = [];
  Json? customVotingSummary;
  final summaryRequests = <Json>[];
  http.Request? formRequest;
  setUpAll(() async {
    await loadTestFonts();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('tr_TR');
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'test',
      accessToken: () async => 'test',
      httpClient: MockClient((request) async {
        Object response = [];
        switch (request.url.pathSegments.last) {
          case 'rpc_get_field_cards':
            response = [
              for (final row in roster)
                {'member_id': row['member_id'], 'overall': 6},
            ];
          case 'rpc_get_roster_form':
            formRequest = request;
            response = formRows;
          case 'rpc_get_match_voting_summary':
            summaryRequests.add(jsonDecode(request.body) as Json);
            response =
                customVotingSummary ??
                {
                  'eligible_voters_count': 2,
                  'voters_count': 0,
                  'is_revealed': false,
                  'players': [],
                };
          case 'rpc_complete_match':
            sent = jsonDecode(request.body);
            response = {'id': 'match', 'status': 'completed'};
          case 'rpc_save_match_totals':
          case 'rpc_submit_match_ratings':
          case 'rpc_save_match_teams':
            sent = jsonDecode(request.body);
            response = {'status': 'teams_ready'};
          case 'matches':
            sent = jsonDecode(request.body);
            response = {'id': 'match'};
        }
        return http.Response(
          jsonEncode(response),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  Future<void> render(
    WidgetTester tester,
    Widget tab, {
    bool assists = true,
    bool voting = true,
    Size size = const Size(360, 780),
    double scale = 1,
    Brightness brightness = Brightness.dark,
  }) async {
    phone(tester, size);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ClubScope(
        club: Club(
          group: {
            'id': 'group',
            'settings': {
              'feature_toggles': {'assists': assists, 'voting': voting},
            },
          },
          member: {'id': 'm0', 'role': 'admin'},
          profile: {},
          reload: () async {},
        ),
        child: RepaintBoundary(
          key: const ValueKey('screen'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: abonmanTheme(brightness),
            home: Scaffold(body: tab),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mobile pitch swaps and publishes the correct coordinates', (
    tester,
  ) async {
    await render(
      tester,
      TeamsTab(
        match: match,
        roster: roster,
        goals: const [
          {'team': 'A', 'assist_member_id': 'm0'},
        ],
        refresh: () {},
      ),
    );
    expect(find.text('Denge %100'), findsOneWidget);
    // Tapping the stat on an editable player must still select the player.
    await tester.tap(find.byIcon(LucideIcons.sportShoe).first);
    await tester.pumpAndSettle();
    final otherKeeper = find.byKey(const ValueKey('r1'));
    await tester.ensureVisible(otherKeeper);
    await tester.pumpAndSettle();
    await tester.tap(otherKeeper);
    await tester.pumpAndSettle();
    final save = find.text('Takımları yayınla');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final slots = (sent!['p_assignments'] as List).cast<Json>();
    expect(slots, hasLength(14));
    expect(slots.first['team'], 'B');
    expect(slots.first['pitchY'], 90);
    expect(slots[1]['team'], 'A');
  });

  testWidgets('dragging from a badge moves the player without a jump', (
    tester,
  ) async {
    await render(
      tester,
      TeamsTab(
        match: match,
        roster: roster,
        goals: const [
          {'team': 'A', 'assist_member_id': 'm2'},
        ],
        refresh: () {},
      ),
    );
    final player = find.byKey(const ValueKey('r2'));
    final start = tester.getCenter(player);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(LucideIcons.sportShoe).first),
    );
    await tester.pump(const Duration(milliseconds: 600));
    const movement = Offset(20, 12);
    await gesture.moveBy(movement);
    await tester.pump();
    expect(
      (tester.getCenter(player) - start - movement).distance,
      lessThan(.1),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Takımları yayınla'), findsOneWidget);
    expect(find.text('1 asist'), findsNothing);
  });

  testWidgets(
    'the pitch joins form by member and updates fairness for a manual swap',
    (tester) async {
      formRequest = null;
      formRows = [
        {'member_id': 'm2', 'avg_rating': 9.5},
        {'member_id': 'm4', 'avg_rating': 9.5},
      ];
      addTearDown(() => formRows = []);
      await render(
        tester,
        TeamsTab(match: match, roster: roster, refresh: () {}),
      );
      expect(jsonDecode(formRequest!.body), {'p_group_id': 'group'});
      expect(
        formRequest!.url.queryParameters['select'],
        'member_id,avg_rating',
      );
      expect(formRequest!.url.queryParameters['member_id'], contains('m13'));
      expect(find.textContaining('Form 9,50'), findsNWidgets(2));
      expect(find.text('Denge %82'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('r2')));
      await tester.pumpAndSettle();
      final otherPlayer = find.byKey(const ValueKey('r3'));
      await tester.ensureVisible(otherPlayer);
      await tester.pumpAndSettle();
      await tester.tap(otherPlayer);
      await tester.pumpAndSettle();
      expect(find.text('Denge %100'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pitch and lineup use icons with counts and accessible match totals',
    (tester) async {
      final finished = {
        ...match,
        'status': 'completed',
        'score_a': 3,
        'score_b': 1,
      };
      const names = [
        'Mert Kaya',
        'Volkan Polat',
        'Emre Öz',
        'Alper Kurt',
        'Selim Yıldız',
        'Sami Tuna',
        'Ali Oral',
        'Okan Sarı',
        'Deniz Ak',
        'Hakan Demir',
        'Murat Şen',
        'Barış Yılmaz',
        'Cem Işık',
        'Fırat Aydın',
      ];
      const numbers = [1, 12, 74, 23, 90, 9, 6, 18, 10, 8, 21, 3, 20, 7];
      final goals = <Json>[
        {'team': 'A', 'scorer_member_id': 'm2', 'assist_member_id': 'm0'},
        {'team': 'A', 'scorer_member_id': 'm2'},
        {'team': 'A', 'scorer_member_id': 'm4'},
        {'team': 'A', 'assist_member_id': 'm2'},
        {'team': 'B', 'scorer_member_id': 'm3'},
        {'team': 'B', 'assist_member_id': 'm2'},
      ];
      Widget teams(List<Json> events) => TeamsTab(
        match: finished,
        roster: [
          for (final (i, player) in roster.indexed)
            {
              ...player,
              'group_members': i == 0
                  ? {'guest_name': names[i]}
                  : {
                      'profiles': {
                        'display_name': names[i],
                        'shirt_number': numbers[i],
                        if (i == 2)
                          'avatar_url': 'https://example.invalid/emre.jpg',
                      },
                    },
            },
        ],
        goals: events,
        refresh: () {},
      );
      await render(tester, teams(goals), size: const Size(390, 884));
      expect(find.text('3 – 1'), findsOneWidget);
      expect(find.text('2-2-2'), findsNWidgets(2));
      expect(find.text('74 E. Öz'), findsOneWidget);
      expect(find.text('M. Kaya'), findsOneWidget);
      expect(find.text('MK'), findsOneWidget);
      final emre = find.byKey(const ValueKey('r2'));
      final avatar = find.descendant(
        of: emre,
        matching: find.byType(PersonAvatar),
      );
      expect(
        tester.widget<PersonAvatar>(avatar).url,
        'https://example.invalid/emre.jpg',
      );
      expect(
        find.descendant(of: emre, matching: find.byType(Image)),
        findsOneWidget,
      );
      final words = RegExp(r'\b(gol|asist)\b', caseSensitive: false);
      expect(find.textContaining(words), findsNothing);
      final both = find.byTooltip('2 gol · 1 asist');
      expect(both, findsNWidgets(2));
      expect(
        find.descendant(of: both, matching: find.text('2')),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: both, matching: find.text('1')),
        findsOneWidget,
      );
      expect(find.descendant(of: emre, matching: find.text('1')), findsNothing);
      expect(find.byTooltip('1 asist'), findsNWidgets(2));
      expect(find.byTooltip('1 gol'), findsNWidgets(4));
      expect(
        find.descendant(
          of: find.byTooltip('1 gol'),
          matching: find.byType(CustomPaint),
        ),
        findsNWidgets(4),
      );
      expect(find.byIcon(LucideIcons.sportShoe), findsNWidgets(4));
      expect(
        find.bySemanticsLabel(
          'Emre Öz, Beyaz, ORT, 74 numara, 2 gol · 1 asist',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Mert Kaya, Beyaz, KL, 1 asist'),
        findsOneWidget,
      );
      await shot(tester, 'teams-goals');
      await tester.tap(both.first);
      await tester.pumpAndSettle();
      expect(find.text('2 gol · 1 asist', findRichText: true), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Beyaz').last);
      await tester.pumpAndSettle();
      await shot(tester, 'teams-lineup');

      await render(
        tester,
        teams(goals),
        size: const Size(320, 700),
        scale: 1.6,
        brightness: Brightness.light,
      );
      expect(both, findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Salı maçı'));
      await tester.pumpAndSettle();
      await shot(tester, 'teams-pitch-large-text');
      await tester.ensureVisible(find.text('Beyaz').last);
      await tester.pumpAndSettle();
      await shot(tester, 'teams-lineup-large-text');

      // A live update and an assist setting change must not leave stale labels.
      await render(
        tester,
        teams(goals),
        assists: false,
        size: const Size(320, 700),
        scale: 1.6,
      );
      expect(find.textContaining(words), findsNothing);
      expect(find.byIcon(LucideIcons.sportShoe), findsNothing);
      expect(find.bySemanticsLabel(RegExp('asist')), findsNothing);
      expect(find.byTooltip('2 gol'), findsNWidgets(2));
      await render(tester, teams([]));
      expect(find.byTooltip(words), findsNothing);
      expect(find.byIcon(LucideIcons.sportShoe), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the pitch shares published match averages with the results tab',
    (tester) async {
      summaryRequests.clear();
      addTearDown(() => customVotingSummary = null);
      final scores = [
        for (final (i, value) in [9.9, null, 8.64, 0, 6.2, 10].indexed)
          {
            'member_id': 'm$i',
            'display_name': nm(i),
            'avg_rating': value,
            'rating_count': i == 4 ? 0 : 2,
            'total_points': 14.8,
          },
      ];
      final finished = {
        ...match,
        'status': 'completed',
        'score_a': 1,
        'score_b': 0,
        'voting_closes_at': '2099-01-01T00:00:00Z',
      };
      Widget tabs(Json fixture) => MatchVoting(
        match: fixture,
        roster: roster,
        child: IndexedStack(
          children: [
            TeamsTab(match: fixture, roster: roster, refresh: () {}),
            PostGameTab(match: fixture, roster: roster, refresh: () {}),
          ],
        ),
      );
      customVotingSummary = {
        'match_id': 'match',
        'is_revealed': false,
        'players': scores,
      };
      await render(tester, tabs(finished));
      expect(summaryRequests, [
        {'p_match_id': 'match'},
      ]);
      expect(find.text('8,6'), findsNothing);
      customVotingSummary = {...customVotingSummary!, 'is_revealed': true};
      final revealed = {
        ...finished,
        'voting_revealed_at': '2026-12-05T18:00:00Z',
      };
      await render(tester, tabs(revealed));
      expect(summaryRequests, hasLength(2));
      expect(find.text('8,6'), findsNWidgets(2));
      expect(find.text('10,0'), findsNWidgets(2));
      expect(
        find.bySemanticsLabel('${nm(2)}, Beyaz, ORT, Maç puanı 8,6'),
        findsOneWidget,
      );
      // Keeper, unrated and zero-vote players must never get a rating badge.
      for (final i in [0, 1, 3, 4]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('r$i')),
            matching: find.textContaining(RegExp(r'\d,\d')),
          ),
          findsNothing,
        );
      }
      await render(tester, tabs(revealed), voting: false);
      expect(find.text('8,6'), findsNothing);
      await render(tester, tabs({...revealed, 'id': 'another'}));
      expect(find.text('8,6'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'four and five across keep ratings and badges by the correct portrait',
    (tester) async {
      const surnames = [
        'Şahin',
        'Aydın',
        'Özcan',
        'Tunç',
        'Kurt',
        'Aras',
        'Gür',
        'Sarı',
        'Uçar',
        'Kaya',
        'Kaplan',
      ];
      final rows = <Json>[];
      for (final side in ['A', 'B']) {
        var i = 0;
        final lines = side == 'A' ? [1, 4, 2, 3, 1] : [1, 5, 3, 2];
        for (final (line, count) in lines.indexed) {
          final y = line == 0
              ? 10.0
              : 20 + (line - 1) * 23 / (lines.length - 2);
          for (var col = 0; col < count; col++, i++) {
            final name = side == 'A'
                ? 'Ali ${surnames[i]}'
                : 'Cem ${surnames[10 - i]}';
            rows.add({
              'id': '$side$i',
              'member_id': '$side$i',
              'team': side,
              'status': 'main',
              'slot_type': line == 0 ? 'gk' : 'outfield',
              'pitch_x': 100 * (col + .5) / count,
              'pitch_y': side == 'A' ? y : 100 - y,
              'group_members': {
                'profiles': {'display_name': name, 'shirt_number': i + 1},
              },
            });
          }
        }
      }
      const averages = [6.5, 6.2, 6.9, 8.6, 7.2, 6.3, 5.7, 6.6, 7.5, 6.8];
      customVotingSummary = {
        'match_id': 'match',
        'is_revealed': true,
        'players': [
          for (final side in ['A', 'B'])
            for (var i = 1; i <= 10; i++)
              {
                'member_id': '$side$i',
                'avg_rating': averages[side == 'A' ? i - 1 : 10 - i],
              },
        ],
      };
      addTearDown(() => customVotingSummary = null);
      final tab = TeamsTab(
        match: {
          ...match,
          'status': 'completed',
          'players_per_side': 11,
          'team_a_formation': '4-2-3-1',
          'voting_revealed_at': '2026-12-05T18:00:00Z',
          'score_a': 4,
          'score_b': 0,
        },
        roster: rows,
        goals: const [
          {'team': 'A', 'scorer_member_id': 'A4', 'assist_member_id': 'A1'},
          {'team': 'A', 'scorer_member_id': 'A4', 'assist_member_id': 'A1'},
          {'team': 'A', 'scorer_member_id': 'A5', 'assist_member_id': 'A4'},
          {'team': 'A', 'scorer_member_id': 'A9', 'assist_member_id': 'A4'},
        ],
        refresh: () {},
      );
      for (final width in [320.0, 390.0, 1024.0]) {
        await render(
          tester,
          tab,
          size: Size(width, 1160),
          scale: width == 320 ? 1.6 : 1,
        );
        expect(find.text('4-2-3-1'), findsOneWidget);
        expect(find.text('5-3-2'), findsOneWidget);
        for (var i = 1; i < 5; i++) {
          final first = tester.getRect(find.byKey(ValueKey('B$i')));
          final next = tester.getRect(find.byKey(ValueKey('B${i + 1}')));
          expect(first.right, lessThan(next.left));
        }
        final player = find.byKey(const ValueKey('A4'));
        Rect inside(Finder child) =>
            tester.getRect(find.descendant(of: player, matching: child));
        final photo = inside(find.byType(PersonAvatar));
        final ball = inside(find.byType(CustomPaint));
        final boot = inside(find.byIcon(LucideIcons.sportShoe));
        expect(ball.left, greaterThan(photo.center.dx + photo.width * .2));
        expect(boot.left, greaterThan(photo.center.dx + photo.width * .2));
        expect(ball.center.dy, lessThan(photo.center.dy));
        expect(boot.center.dy, greaterThan(photo.center.dy));
        final rating = inside(find.text('8,6'));
        expect(rating.center.dx, closeTo(photo.center.dx, 1));
        expect(rating.center.dy, greaterThan(photo.bottom));
        expect(rating.overlaps(boot), isFalse);
        expect(inside(find.text('5 A. Kurt')).top, greaterThan(rating.bottom));
        final counts = find.descendant(of: player, matching: find.text('2'));
        expect(counts, findsNWidgets(2));
        expect(
          tester.getRect(counts.first).right,
          lessThan(tester.getRect(player).right),
        );
        expect(tester.takeException(), isNull);
        if (width == 390 || width == 320) {
          await shot(tester, 'teams-ratings-${width.toInt()}');
        }
        if (width == 390) {
          await tester.ensureVisible(find.text('Beyaz').last);
          await tester.pumpAndSettle();
          await shot(tester, 'teams-ratings-list');
        }
      }
    },
  );

  testWidgets('save multiple players and undo a tap in one request', (
    tester,
  ) async {
    sent = null;
    await render(
      tester,
      PostGameTab(match: match, roster: roster, refresh: () {}),
    );
    final button = find.text('Golleri ve asistleri düzenle');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    Future<void> press(String tip) async {
      final target = find.byTooltip(tip);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await press('${nm(0)} · Gol artır');
    await press('${nm(0)} · Gol artır');
    await press('${nm(2)} · Asist artır');
    await press('${nm(2)} · Asist artır');
    await press('${nm(2)} · Asist azalt');
    expect(sent, isNull);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, 1200));
    await tester.pumpAndSettle();
    await shot(tester, 'match-totals');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(sent!['p_group_id'], 'group');
    expect(sent!['p_match_id'], 'match');
    expect(sent!['p_changes'], [
      {
        'member_id': 'm0',
        'team': 'A',
        'old_goals': 0,
        'old_assists': 0,
        'goals': 2,
        'assists': 0,
      },
      {
        'member_id': 'm2',
        'team': 'A',
        'old_goals': 0,
        'old_assists': 0,
        'goals': 0,
        'assists': 1,
      },
    ]);
    expect(tester.takeException(), isNull);
  });

  for (final skipAll in [false, true]) {
    testWidgets('optional ballot without MVP, skip all = $skipAll', (
      tester,
    ) async {
      sent = null;
      await render(
        tester,
        PostGameTab(
          match: {
            ...match,
            'status': 'completed',
            'score_a': 2,
            'score_b': 1,
            'voting_closes_at': '2099-01-01T12:00:00Z',
          },
          roster: [
            ...roster.take(4),
            {
              ...roster[4],
              'group_members': {'guest_name': 'Mert', 'guest_position': 'KL'},
            },
          ],
          refresh: () {},
        ),
      );
      await tester.tap(find.text('Oyuncuları puanla'));
      await tester.pumpAndSettle();
      expect(find.text('Kalecilik'), findsNothing);
      expect(find.text('0 / 2 oyuncu puanlandı'), findsOneWidget);
      if (skipAll) {
        await tester.ensureVisible(find.text('Puan vermeden bitir'));
        await tester.tap(find.text('Puan vermeden bitir'));
      } else {
        await tester.tap(find.text('Atla'));
        await tester.pumpAndSettle();
        expect(find.text(nm(3)), findsOneWidget);
        // All skills are visible, but only the overall rating is required.
        expect(find.text('Zorunlu'), findsOneWidget);
        expect(find.text('Detaylı puan (isteğe bağlı)'), findsOneWidget);
        for (final skill in skills.values) {
          expect(find.text(skill), findsOneWidget);
        }
        expect(find.textContaining('Hızlı'), findsNothing);
        final cell = find.bySemanticsLabel(RegExp(r'^7 / 10(?:\n7)?$'));
        await tester.ensureVisible(cell);
        await tester.tap(cell);
        await tester.pumpAndSettle();
        expect(find.text('Zorunlu'), findsNothing);
        await tester.tap(find.text('MVP seçimine geç'));
        await tester.pumpAndSettle();
        expect(find.text('Maçın oyuncusu kim?'), findsOneWidget);
        expect(find.text('Puanlar'), findsOneWidget);
        await tester.tap(find.text('MVP seçmeden devam et'));
        await tester.pumpAndSettle();
        expect(find.text('MVP seçilmedi'), findsOneWidget);
        expect(find.text('Puan verilmedi'), findsOneWidget);
        await tester.tap(find.text('Oylarımı gönder'));
      }
      await tester.pumpAndSettle();
      final submitted = (sent!['p_ratings'] as List).cast<Json>();
      if (skipAll) {
        expect(submitted, isEmpty);
      } else {
        expect(submitted.single['target_member_id'], 'm3');
        expect(submitted.single['is_mvp_vote'], false);
        expect(submitted.single['overall'], 7);
        expect(submitted.single['attributes'], isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('finishing a game confirms the score and opens voting', (
    tester,
  ) async {
    sent = null;
    await render(
      tester,
      PostGameTab(match: match, roster: roster, refresh: () {}),
    );
    await tester.tap(find.text('Skoru gir'));
    // The opener keeps a progress indicator running while the sheet is up.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('Gol artır').first);
    await tester.pump();
    await tester.tap(find.text('Maçı bitir ve oylamayı aç'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(sent, isNull);
    await tester.tap(find.text('Maçı tamamla'));
    await tester.pumpAndSettle();
    expect(sent!['p_match_id'], 'match');
    expect(sent!['p_score_a'], 1);
    expect(sent!['p_score_b'], 0);
  });

  testWidgets('ballot keeps match-time positions after profile changes', (
    tester,
  ) async {
    sent = null;
    await render(
      tester,
      PostGameTab(
        match: {
          ...match,
          'status': 'completed',
          'score_a': 2,
          'score_b': 1,
          'voting_closes_at': '2099-01-01T12:00:00Z',
        },
        roster: [
          ...roster.take(2),
          {...roster[2], 'was_keeper': true},
          {
            ...roster[3],
            'was_keeper': false,
            'group_members': {
              'profiles': {'display_name': nm(3), 'primary_position': 'KL'},
            },
          },
        ],
        refresh: () {},
      ),
    );
    await tester.tap(find.text('Oyuncuları puanla'));
    await tester.pumpAndSettle();
    expect(find.text(nm(3)), findsOneWidget);
    expect(find.text(nm(2)), findsNothing);
    final cell = find.bySemanticsLabel(RegExp(r'^9 / 10(?:\n9)?$'));
    await tester.ensureVisible(cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    await tester.tap(find.text('MVP seçimine geç'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MVP seçmeden devam et'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oylarımı gönder'));
    await tester.pumpAndSettle();
    final ratings = (sent!['p_ratings'] as List).cast<Json>();
    expect(ratings.single['target_member_id'], 'm3');
  });

  testWidgets(
    'keeper can rate field players, excluding self, other keepers and no-shows',
    (tester) async {
      sent = null;
      final goalRows = <Json>[
        {'team': 'A', 'scorer_member_id': 'm2', 'assist_member_id': 'm3'},
        {'team': 'A', 'scorer_member_id': 'm2', 'assist_member_id': null},
        {'team': 'B', 'scorer_member_id': 'm5', 'assist_member_id': 'm4'},
      ];
      await render(
        tester,
        PostGameTab(
          goals: goalRows,
          match: {
            ...match,
            'status': 'completed',
            'score_a': 2,
            'score_b': 1,
            'voting_closes_at': '2099-01-01T12:00:00Z',
          },
          roster: [
            ...roster.take(3),
            {...roster.last, 'status': 'no_show'},
          ],
          refresh: () {},
        ),
      );
      await tester.tap(find.text('Oyuncuları puanla'));
      await tester.pumpAndSettle();
      expect(find.text(nm(2)), findsOneWidget);
      await shot(tester, 'ballot-entry');
      final genel = find.bySemanticsLabel(RegExp(r'^8 / 10(?:\n8)?$'));
      await tester.ensureVisible(genel);
      await tester.tap(genel);
      await tester.pumpAndSettle();
      await shot(tester, 'field-rating');
      // The optional skills can be hidden and reopened.
      await tester.tap(find.text('Detaylı puan (isteğe bağlı)'));
      await tester.pumpAndSettle();
      expect(find.text('Hız'), findsNothing);
      await tester.tap(find.text('Detaylı puan (isteğe bağlı)'));
      await tester.pumpAndSettle();
      for (final skill in skills.values) {
        final cell = find.bySemanticsLabel(
          RegExp('^${RegExp.escape(skill)}: 9 / 10(?:\\n9)?\$'),
        );
        await tester.ensureVisible(cell);
        await tester.tap(cell);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('MVP seçimine geç'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(nm(2)));
      await tester.pumpAndSettle();
      await shot(tester, 'ballot-mvp');
      await tester.tap(find.text('Devam et'));
      await tester.pumpAndSettle();
      expect(find.text('Değiştir'), findsOneWidget);
      expect(find.text('Maçın oyuncusu'), findsOneWidget);
      expect(find.text('Genel puanın 8 / 10'), findsOneWidget);
      await shot(tester, 'ballot-review');
      await tester.tap(find.text('Oylarımı gönder'));
      await tester.pumpAndSettle();
      final ratings = (sent!['p_ratings'] as List).cast<Json>();
      expect(ratings.single['target_member_id'], 'm2');
      expect(ratings.single['is_mvp_vote'], isTrue);
      expect(ratings.single['overall'], 8);
      expect(ratings.single['attributes'], {
        for (final key in skills.keys) key: 9,
      });
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Genel puan is required, half-filled detail is dropped and the MVP comes from rated players',
    (tester) async {
      sent = null;
      final goalRows = <Json>[
        {'team': 'A', 'scorer_member_id': 'm2', 'assist_member_id': 'm3'},
        {'team': 'A', 'scorer_member_id': 'm2', 'assist_member_id': null},
        {'team': 'B', 'scorer_member_id': 'm5', 'assist_member_id': 'm4'},
      ];
      await render(
        tester,
        PostGameTab(
          goals: goalRows,
          match: {
            ...match,
            'status': 'completed',
            'score_a': 2,
            'score_b': 1,
            'voting_closes_at': '2099-01-01T12:00:00Z',
          },
          roster: roster.take(6).toList(),
          refresh: () {},
        ),
      );
      await tester.tap(find.text('Oyuncuları puanla'));
      await tester.pumpAndSettle();
      Future<void> genel(int n) async {
        final cell = find.bySemanticsLabel(RegExp('^$n / 10(?:\\n$n)?\$'));
        await tester.ensureVisible(cell);
        await tester.tap(cell);
        await tester.pumpAndSettle();
      }

      Future<void> next(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      // Genel puan is required: advancing without it only warns.
      await next('Sonraki oyuncu');
      expect(
        find.text('Devam etmek için genel puan seç ya da Atla ile geç.'),
        findsOneWidget,
      );
      expect(find.text(nm(2)), findsOneWidget);
      expect(find.text('2 gol'), findsOneWidget);
      await genel(9);
      // A single skill is a half-filled detail: it blocks and can be dropped.
      final pace = find.bySemanticsLabel(
        RegExp('^${RegExp.escape(skills.values.first)}: 4 / 10(?:\\n4)?\$'),
      );
      await tester.ensureVisible(pace);
      await tester.tap(pace);
      await tester.pumpAndSettle();
      await next('Sonraki oyuncu');
      expect(find.textContaining('Detay yarım kaldı'), findsOneWidget);
      expect(find.text(nm(2)), findsOneWidget);
      await tester.tap(find.text('Detayı kaldır'));
      await tester.pumpAndSettle();
      await next('Sonraki oyuncu');
      expect(find.text(nm(3)), findsOneWidget);
      await genel(7);
      await next('Sonraki oyuncu');
      await genel(6);
      await next('Sonraki oyuncu');
      expect(find.text(nm(5)), findsOneWidget);
      await genel(8);
      // Skipping clears Genel puan, and Geri al brings it back.
      await tester.tap(find.text('Atla'));
      await tester.pumpAndSettle();
      expect(find.text('Maçın oyuncusu kim?'), findsOneWidget);
      expect(find.text(nm(5)), findsNothing);
      await tester.tap(find.text('Geri al'));
      await tester.pumpAndSettle();
      expect(find.text(nm(5)), findsOneWidget);
      await next('MVP seçimine geç');
      expect(find.text('Maçın oyuncusu kim?'), findsOneWidget);
      // Every rated player is a card; nobody is selected yet.
      for (final name in [nm(2), nm(3), nm(4), nm(5)]) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text('2 gol'), findsOneWidget);
      expect(find.text('1 gol'), findsOneWidget);
      expect(find.text('MVP seçmeden devam et'), findsOneWidget);
      await tester.ensureVisible(find.text(nm(5)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(nm(5)));
      await tester.pumpAndSettle();
      expect(find.text('MVP seçmeden devam et'), findsNothing);
      await shot(tester, 'ballot-mvp-grid');
      await next('Devam et');
      expect(find.text('Maçın oyuncusu'), findsOneWidget);
      expect(find.text('Genel puanın 8 / 10'), findsOneWidget);
      await tester.tap(find.text('Oylarımı gönder'));
      await tester.pumpAndSettle();
      final ratings = (sent!['p_ratings'] as List).cast<Json>();
      expect(ratings.map((r) => r['target_member_id']), [
        'm2',
        'm3',
        'm4',
        'm5',
      ]);
      expect(ratings.map((r) => r['overall']), [9, 7, 6, 8]);
      expect(ratings.map((r) => r['attributes']), everyElement(isNull));
      expect(ratings.map((r) => r['is_mvp_vote']), [false, false, false, true]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'larger text keeps the rating controls and validation reachable on a small phone',
    (tester) async {
      await render(
        tester,
        PostGameTab(
          match: {
            ...match,
            'status': 'completed',
            'score_a': 1,
            'score_b': 0,
            'voting_closes_at': '2099-01-01T12:00:00Z',
          },
          goals: const [
            {'team': 'A', 'scorer_member_id': 'm2', 'assist_member_id': 'm0'},
          ],
          roster: roster.take(4).toList(),
          refresh: () {},
        ),
        size: const Size(320, 700),
        scale: 1.6,
        brightness: Brightness.light,
      );
      expect(find.text('Oyuncu sıralaması'), findsNothing);
      await tester.ensureVisible(find.text('Oyuncuları puanla'));
      await tester.tap(find.text('Oyuncuları puanla'));
      await tester.pumpAndSettle();
      await shot(tester, 'ballot-large');
      final physics = find.bySemanticsLabel(RegExp(r'^Fizik: 10 / 10'));
      await tester.ensureVisible(physics);
      await tester.tap(physics);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sonraki oyuncu'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Devam etmek için').hitTestable(),
        findsOneWidget,
      );
      final overall = find.descendant(
        of: find.byType(TenPointPicker).first,
        matching: find.text('10'),
      );
      await tester.ensureVisible(overall);
      await tester.tap(overall);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sonraki oyuncu'));
      await tester.pumpAndSettle();
      expect(find.text('Detayı kaldır').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Detayı kaldır'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sonraki oyuncu'));
      await tester.pumpAndSettle();
      expect(find.text(nm(3)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'revealed match results show ranks, ties by stat and the point breakdown',
    (tester) async {
      customVotingSummary = {
        'eligible_voters_count': 6,
        'voters_count': 6,
        'is_revealed': true,
        'mvp_member_id': 'm2',
        'weights': {
          'rating': 1,
          'goal': 1,
          'assist': 0.5,
          'win': 0.5,
          'mvp_vote_share': 2,
        },
        'players': [
          {
            'member_id': 'm2',
            'display_name': nm(2),
            'avg_rating': 8.8,
            'goals': 2,
            'assists': 1,
            'won': true,
            'mvp_votes': 4,
            'mvp_vote_share': 0.67,
            'total_points': 13.14,
            'is_mvp': true,
          },
          {
            'member_id': 'm3',
            'display_name': nm(3),
            'avg_rating': 7.5,
            'goals': 1,
            'assists': 0,
            'won': false,
            'mvp_votes': 1,
            'mvp_vote_share': 0.17,
            'total_points': 8.84,
            'is_mvp': false,
          },
          {
            'member_id': 'm4',
            'display_name': nm(4),
            'avg_rating': 7.0,
            'goals': 0,
            'assists': 1,
            'won': true,
            'mvp_votes': 0,
            'mvp_vote_share': 0,
            'total_points': 8.0,
            'is_mvp': false,
          },
        ],
      };
      addTearDown(() => customVotingSummary = null);
      final tab = PostGameTab(
        match: {
          ...match,
          'status': 'completed',
          'score_a': 3,
          'score_b': 1,
          'mvp_member_id': 'm2',
          'voting_revealed_at': '2026-12-04T12:00:00Z',
        },
        roster: roster.take(6).toList(),
        refresh: () {},
      );
      await render(tester, tab);
      final resultsTitle = find.text('Oyuncu sıralaması');
      expect(resultsTitle.hitTestable(), findsOneWidget);
      await tester.ensureVisible(resultsTitle);
      await tester.pumpAndSettle();
      expect(find.text('MVP'), findsOneWidget);
      expect(find.text('4 MVP oyu'), findsOneWidget);
      expect(find.text('Puan detayı'), findsNWidgets(3));
      expect(find.text('1.'), findsOneWidget);
      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(top(nm(3)), lessThan(top(nm(4))));
      await shot(tester, 'ballot-results');
      if (store) await shot(tester, 'voting-podium');
      await tester.tap(find.text('Asist'));
      await tester.pumpAndSettle();
      expect(top(nm(4)), lessThan(top(nm(3))));
      expect(find.text('1.'), findsNWidgets(2));
      expect(find.text('3.'), findsOneWidget);
      await tester.tap(find.text('Toplam puan'));
      await tester.pumpAndSettle();
      expect(top(nm(3)), lessThan(top(nm(4))));
      await tester.tap(find.text('Puan detayı').first);
      await tester.pumpAndSettle();
      expect(find.text('Oy ortalaması (10 üzerinden)'), findsOneWidget);
      expect(find.text('Toplam'), findsOneWidget);
      Navigator.of(tester.element(find.text('Toplam'))).pop();
      await tester.pumpAndSettle();
      await render(
        tester,
        tab,
        assists: false,
        size: const Size(320, 700),
        scale: 1.6,
        brightness: Brightness.light,
      );
      await tester.ensureVisible(resultsTitle);
      await tester.pumpAndSettle();
      expect(find.text('Asist'), findsNothing);
      expect(find.textContaining('asist'), findsNothing);
      await shot(tester, 'results-large');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
