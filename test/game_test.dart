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
    nm(i),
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
          nm(i),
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
  const pendingSummary = {
    'eligible_voters_count': 2,
    'voters_count': 0,
    'is_revealed': false,
    'players': [],
  };
  Json votingSummary = pendingSummary;
  List<Json> formRows = [];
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
            response = votingSummary;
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

  Future<void> render(WidgetTester tester, Widget tab) async {
    phone(tester, const Size(360, 780));
    await tester.pumpWidget(
      ClubScope(
        club: Club(
          group: {'id': 'group'},
          member: {'id': 'm0', 'role': 'admin'},
          profile: {},
          reload: () async {},
        ),
        child: RepaintBoundary(
          key: const ValueKey('screen'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: abonmanTheme(Brightness.dark),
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
      TeamsTab(match: match, roster: roster, refresh: () {}),
    );
    expect(find.text('Denge %100'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('r0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('r1')));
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
      await tester.tap(find.byKey(const ValueKey('r3')));
      await tester.pumpAndSettle();
      expect(find.text('Denge %100'), findsOneWidget);
      expect(tester.takeException(), isNull);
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

  for (final mode in ['skip all', 'overall only', 'detailed with MVP']) {
    testWidgets('ballot: $mode', (tester) async {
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
      expect(find.text('Hızlı puanla'), findsNothing);
      expect(find.text('Hızlı mod'), findsNothing);
      expect(find.text('1. oyuncu · toplam 2'), findsOneWidget);
      expect(find.text('MVP seç'), findsOneWidget);
      if (mode == 'skip all') {
        await tester.ensureVisible(find.text('Puan vermeden bitir'));
        await tester.tap(find.text('Puan vermeden bitir'));
      } else {
        await tester.tap(find.text('Atla'));
        await tester.pumpAndSettle();
        expect(find.text(nm(3)), findsOneWidget);
        await shot(tester, 'ballot-empty');
        // Next is blocked until an overall rating is chosen.
        await tester.tap(find.text('MVP seçimine geç'));
        await tester.pumpAndSettle();
        expect(
          find.text('Devam etmek için bir puan seç ya da Atla.'),
          findsOneWidget,
        );
        await tester.tap(find.bySemanticsLabel('Genel puan 8 / 10'));
        await tester.pumpAndSettle();
        expect(find.text('İyi oynadı'), findsOneWidget);
        if (mode == 'detailed with MVP') {
          await tester.tap(find.text('Özellik puanları'));
          await tester.pumpAndSettle();
          for (final skill in skills.values) {
            final cell = find.bySemanticsLabel(
              RegExp('^${RegExp.escape(skill)}: 7 / 10(?:\\n7)?\$'),
            );
            await tester.ensureVisible(cell);
            await tester.tap(cell);
            await tester.pump();
          }
          await tester.pumpAndSettle();
          await shot(tester, 'ballot-rated');
        }
        await tester.tap(find.text('MVP seçimine geç'));
        await tester.pumpAndSettle();
        expect(find.text('Maçın oyuncusu kim?'), findsOneWidget);
        expect(find.text('Puan ver'), findsOneWidget);
        expect(find.text('MVP seçmeden gönder'), findsOneWidget);
        if (mode == 'detailed with MVP') {
          await tester.tap(find.text(nm(3)));
          await tester.pumpAndSettle();
          expect(find.text('Maçın oyuncusu: ${nm(3)}'), findsOneWidget);
          await shot(tester, 'ballot-mvp');
          await tester.tap(find.text('Oylarımı gönder'));
        } else {
          await tester.tap(find.text('MVP seçmeden gönder'));
        }
      }
      await tester.pumpAndSettle();
      final submitted = (sent!['p_ratings'] as List).cast<Json>();
      if (mode == 'skip all') {
        expect(submitted, isEmpty);
      } else {
        final vote = submitted.single;
        expect(vote['target_member_id'], 'm3');
        expect(vote['overall'], 8);
        expect(vote['is_mvp_vote'], mode == 'detailed with MVP');
        expect(
          vote['attributes'],
          mode == 'detailed with MVP'
              ? {for (final key in skills.keys) key: 7}
              : isNull,
        );
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('revealed voting shows a podium with the MVP marked', (
    tester,
  ) async {
    votingSummary = {
      'eligible_voters_count': 4,
      'voters_count': 4,
      'is_revealed': true,
      'players': [
        for (final (i, name) in ['Kerem', 'Baran', 'Deniz', 'Ozan'].indexed)
          {
            'member_id': 'm$i',
            'display_name': name,
            'avg_rating': 8.4 - i,
            'mvp_votes': i == 1 ? 3 : 0,
            'is_mvp': i == 1,
            'total_points': 9.2 - i * 1.1,
            'goals': 2 - i ~/ 2,
            'assists': 1,
            'won': i.isEven,
            'mvp_vote_share': i == 1 ? .75 : 0,
          },
      ],
    };
    addTearDown(() => votingSummary = pendingSummary);
    await render(
      tester,
      PostGameTab(
        match: {
          ...match,
          'status': 'completed',
          'score_a': 3,
          'score_b': 2,
          'voting_closes_at': '2000-01-01T12:00:00Z',
          'voting_revealed_at': '2000-01-01T12:00:00Z',
        },
        roster: roster,
        refresh: () {},
      ),
    );
    // The taller store device shows the podium without scrolling.
    if (!store) {
      await tester.scrollUntilVisible(find.text('Maç puanları'), 300);
      await tester.pumpAndSettle();
    }
    expect(find.bySemanticsLabel(RegExp(r'^1\. Kerem')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^2\. Baran')), findsOneWidget);
    await shot(tester, 'voting-podium');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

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
    await tester.tap(find.bySemanticsLabel('Genel puan 9 / 10'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MVP seçimine geç'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MVP seçmeden gönder'));
    await tester.pumpAndSettle();
    final ratings = (sent!['p_ratings'] as List).cast<Json>();
    expect(ratings.single['target_member_id'], 'm3');
  });

  testWidgets(
    'keeper can rate field players, excluding self, other keepers and no-shows',
    (tester) async {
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
            ...roster.take(3),
            {...roster.last, 'status': 'no_show'},
          ],
          refresh: () {},
        ),
      );
      await tester.tap(find.text('Oyuncuları puanla'));
      await tester.pumpAndSettle();
      expect(find.text(nm(2)), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Genel puan 9 / 10'));
      await tester.pumpAndSettle();
      expect(find.text('Çok iyiydi'), findsOneWidget);
      await shot(tester, 'field-rating');
      await tester.tap(find.text('MVP seçimine geç'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(nm(2)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oylarımı gönder'));
      await tester.pumpAndSettle();
      final ratings = (sent!['p_ratings'] as List).cast<Json>();
      expect(ratings.single['target_member_id'], 'm2');
      expect(ratings.single['is_mvp_vote'], isTrue);
      expect(ratings.single['overall'], 9);
      expect(ratings.single['attributes'], isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
