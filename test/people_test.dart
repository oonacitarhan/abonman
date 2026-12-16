import 'package:abonman/core.dart';
import 'package:abonman/people/card.dart';
import 'package:abonman/people/data.dart';
import 'package:abonman/people/rank.dart';
import 'package:abonman/people/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Json _player(String name, {int games = 4, int goals = 3, int assists = 1}) => {
  'display_name': name,
  'username': 'isikk',
  'positions': ['ORT', 'FOR'],
  'shirt_number': 17,
  'dominant_foot': 'İkisi',
  'role': 'admin',
  'is_guest': false,
  'overall': 4.25,
  'vote_count': 12,
  for (final key in attributes.keys) key: 4.25,
  'avg_rating': 4.25,
  'mvps': 0,
  'rating_form': [4.5, 3.8],
  'matches_played': games,
  'assists': assists,
  'goals': goals,
  'wins': 2,
  'win_rate': 50,
};

void main() {
  test('Turkish and ASCII searches cover secondary roles, shirt number and nickname', () {
    final row = _player('Işık İpek Öztürk');
    for (final query in [
      'isik',
      'İPEK',
      'öztürk',
      'OZTURK',
      'forvet',
      '@isikk',
      '#17',
    ]) {
      expect(matchesSearch(row, query), isTrue, reason: query);
    }
    expect(matchesSearch(row, 'Defans'), isFalse);
    expect(rating(4.25), '4,25');
    expect(rating(null), '—');
  });

  testWidgets(
    'keeper profiles show identity but no skills, summary or editing action',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerCard(
              {
                ..._player('Eren'),
                'positions': ['KL', 'DEF'],
                'overall': null,
              },
              showScores: true,
              edit: () {},
            ),
          ),
        ),
      );
      expect(find.text('Eren'), findsOneWidget);
      expect(find.text('Şut'), findsNothing);
      expect(find.textContaining('maç oyu'), findsNothing);
      expect(find.text('Başlangıç puanlarını düzenle'), findsNothing);
    },
  );

  test('Turkish alphabetical order breaks rating and vote ties', () {
    final rows =
        [
            'İpek',
            'Işık',
            'Çağrı',
            'Ceyda',
            'Zuhal',
            'Çınar',
          ].map((s) => _player(s)).toList()
          ..sort((a, b) => comparePlayers(a, b, ['overall', 'vote_count']));
    expect(rows.map((r) => r.name), [
      'Ceyda',
      'Çağrı',
      'Çınar',
      'Işık',
      'İpek',
      'Zuhal',
    ]);
  });

  test('Leaderboards honor assists toggle, sample size and duo membership', () {
    final Standings data = (
      period: null,
      seasons: <Json>[],
      completed: 5,
      players: [
        _player('Ali', assists: 7),
        _player('Mete', goals: 4),
        _player('Cem', goals: 12, games: 1),
      ],
      duos: <Json>[
        {
          'member_a_id': '1',
          'member_b_id': '2',
          'member_a_name': 'Ali',
          'member_b_name': 'Mete',
          'win_rate': 75,
        },
        {
          'member_a_id': '3',
          'member_b_id': '4',
          'member_a_name': 'Can',
          'member_b_name': 'Mert',
          'win_rate': 50,
        },
      ],
    );
    List<String> names(bool assists) => rankTable(
      data,
      TableKind.scoring,
      'rate',
      query: '',
      minimumThree: true,
      assists: assists,
    ).map((r) => r.name).toList();
    expect(names(true), ['Ali', 'Mete']);
    expect(names(false), ['Mete', 'Ali']);
    expect(
      rankTable(
        data,
        TableKind.pair,
        'win_rate',
        query: 'm',
        partner: '2',
      ).single['member_a_id'],
      '1',
    );
  });

  test('Match outcomes follow the player’s side and hide missing results', () {
    String? result(String? team, int? a, int? b) => outcome({
      'match_registrations': [
        {'team': team},
      ],
      'score_a': a,
      'score_b': b,
    });
    expect(result('A', 2, 3), 'M');
    expect(result('B', 2, 3), 'G');
    expect(result('A', 2, 2), 'B');
    expect(result(null, 2, 2), isNull);
    expect(result('A', null, 2), isNull);
  });

  for (final mode in Brightness.values) {
    testWidgets(
      'Player card and controls fit small screens with large text ($mode)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final player = _player('Muhammed Mustafa Çağrı Özışık');
        await tester.pumpWidget(
          MaterialApp(
            theme: abonmanTheme(mode),
            home: MediaQuery(
              data: MediaQueryData.fromView(tester.view)
                  .copyWith(textScaler: TextScaler.linear(1.4)),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: pagePadding,
                  child: Column(
                    children: [
                      PageHead(
                        'Kadro',
                        subtitle: '200 üye · 13 misafir',
                        trailing: SortMenu(
                          const {'overall': 'Genel puan'},
                          'overall',
                          (_) {},
                        ),
                      ),
                      PlayerCard(player, showScores: true, edit: () {}),
                      RatingsEditor(player),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Kalecilik'), findsNothing);
        expect(find.text('12 maç oyu'), findsOneWidget);
        expect(find.text('4,25'), findsNWidgets(5));
      },
    );
  }
}
