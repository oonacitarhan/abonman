import 'package:abonman/core.dart';
import 'package:abonman/matches/fixture.dart';
import 'package:abonman/matches/registration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

Json registration(
  String id,
  int order, {
  String status = 'main',
  bool keeper = false,
  int? place,
}) => {
  'member_id': id,
  'queue_order': order,
  'status': status,
  'waitlist_position': place,
  'slot_type': keeper ? 'gk' : 'outfield',
  'group_members': {
    'profiles': {'display_name': 'Oyuncu $id'},
  },
};

Fixture fixture({
  List<Json> rows = const [],
  bool quota = false,
  String status = 'open',
}) => Fixture({
  'id': 'match-id',
  'title': 'Çarşamba Halı Saha',
  'players_per_side': 3,
  'signup_opens_at': '2001-01-01T12:00:00Z',
  'kickoff_at': '2099-01-01T18:00:00Z',
  'status': status,
  'gk_quota_enabled': quota,
  'gk_quota_count': 2,
  'match_registrations': rows,
});

Widget wrap(Fixture m, {double scale = 1}) => ClubScope(
  club: Club(
    group: {'id': 'group', 'name': 'Saha'},
    member: {'id': 'me'},
    profile: {},
    reload: () async {},
  ),
  child: MaterialApp(
    theme: abonmanTheme(Brightness.dark),
    home: Scaffold(
      body: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [MatchCard(m, open: () {}, refresh: () async {})],
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  test(
    'Season preview uses Turkish dates across New Year and inclusive bounds',
    () {
      final seasons = <Json>[
        {'name': 'Kış', 'start_date': '2030-12-19', 'end_date': '2031-02-06'},
        {'name': 'Bahar', 'start_date': '2031-02-01', 'end_date': null},
      ];
      String? preview(String iso) =>
          seasonAtKickoff(seasons, DateTime.parse(iso));
      expect(preview('2030-12-18T20:59Z'), isNull);
      expect(preview('2030-12-18T21:00Z'), 'Kış');
      expect(preview('2031-02-06T20:59Z'), 'Kış');
      expect(preview('2031-02-06T21:00Z'), 'Bahar');
    },
  );

  test('Waitlist positions come from the database, not the client', () {
    final m = fixture(
      rows: [
        registration('me', 8, status: 'waitlist', place: 2),
        registration('a', 6, status: 'main'),
        registration('b', 1, status: 'cancelled'),
        registration('c', 2, status: 'waitlist', place: 1),
        registration('d', 4, status: 'declined'),
      ],
    );
    expect(m.waiting.first['member_id'], 'c');
    expect(m.position('me'), 2);
    expect(m.position('d'), isNull);
    expect(m.position('absent'), isNull);
    expect(m.shareMessage(includeRoster: false), isNot(contains('Oyuncu')));
    expect(
      m.shareMessage(includeRoster: true),
      contains('1. Oyuncu c\n2. Oyuncu me'),
    );
    expect(m.shareMessage(includeRoster: true), isNot(contains('Oyuncu b')));
  });

  test('Reserved slots signal the correct queue for each role', () {
    final field = [for (var i = 0; i < 4; i++) registration('$i', i)];
    final keepers = [
      registration('k', 4, keeper: true),
      registration('kk', 5, keeper: true),
    ];
    final m = fixture(rows: field, quota: true);
    expect(m.slotFull(false), isTrue);
    expect(m.slotFull(true), isFalse);
    expect(fixture(rows: keepers, quota: true).slotFull(true), isTrue);
    expect(fixture(rows: field).slotFull(false), isFalse);
    expect(fixture(rows: [...field, ...keepers]).slotFull(false), isTrue);
  });

  test('Signup opens on time, locks and completed status have priority', () {
    final m = fixture(status: 'scheduled');
    expect(
      m.stateAt(m.opens.subtract(const Duration(seconds: 1))),
      'scheduled',
    );
    expect(m.stateAt(m.opens), 'open');
    expect(m.stateAt(m.kickoff), 'started');
    for (final s in ['locked', 'completed', 'cancelled', 'teams_ready']) {
      expect(fixture(status: s).stateAt(m.opens), s);
    }
    expect(m.late(m.kickoff.subtract(const Duration(minutes: 179)), 3), isTrue);
    expect(m.late(m.kickoff.subtract(const Duration(hours: 3)), 3), isFalse);
    expect(m.late(m.kickoff, 3), isFalse);
  });

  test(
    'Turkey wall time is independent of device zone and rolls over weeks',
    () {
      expect(
        kickoffInstant(
          DateTime.utc(2026, 1, 1),
          const TimeOfDay(hour: 1, minute: 5),
        ),
        DateTime.utc(2025, 12, 31, 22, 5),
      );
      expect(
        nextKickoff(DateTime.utc(2026, 12, 15, 16), 2, '21:00'),
        DateTime.utc(2026, 12, 15, 18),
      );
      expect(
        nextKickoff(DateTime.utc(2026, 12, 15, 17), 2, '21:00'),
        DateTime.utc(2026, 12, 22, 18),
      );
      expect(
        nextKickoff(DateTime.utc(2026, 12, 15, 22), 0, '18:00'),
        DateTime.utc(2026, 12, 20, 15),
      );
      expect(repeatTitle('Salı #12'), 'Salı #13');
      expect(repeatTitle('19. Hafta'), '20. Hafta');
      expect(repeatTitle('Pazar 2026'), 'Pazar 2026');
    },
  );

  testWidgets(
    'Narrow phones show available keeper slot and reflect a promotion',
    (tester) async {
      tester.view.physicalSize = const Size(320, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final field = [for (var i = 0; i < 4; i++) registration('$i', i)];
      await tester.pumpWidget(
        wrap(fixture(rows: field, quota: true), scale: 1.25),
      );
      expect(find.text('Yedek sırasına gir'), findsOneWidget);
      await tester.tap(find.text('Kaleci'));
      await tester.pumpAndSettle();
      expect(find.text('Kaleci olarak katıl'), findsOneWidget);
      await tester.pumpWidget(
        wrap(
          fixture(
            rows: [
              ...field,
              registration('me', 5, status: 'waitlist', place: 1),
            ],
          ),
          scale: 1.25,
        ),
      );
      expect(find.text('Yedek #1'), findsOneWidget);
      await tester.pumpWidget(
        wrap(fixture(rows: [...field, registration('me', 5)]), scale: 1.25),
      );
      expect(find.text('Asil kadrodasın'), findsOneWidget);
      expect(find.text('Sıradan ayrıl'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
