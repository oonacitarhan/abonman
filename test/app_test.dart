import 'package:abonman/auth.dart';
import 'package:abonman/core.dart';
import 'package:abonman/main.dart';
import 'package:abonman/management/groups.dart';
import 'package:abonman/matches/matches.dart';
import 'package:abonman/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots.dart';

final club = Club(
  group: {'id': 'group', 'name': 'Çarşamba Ekibi'},
  member: {'id': 'me', 'role': 'member'},
  profile: {},
  reload: () async {},
);

Widget preview(Widget page, Brightness brightness, {bool owner = false}) =>
    Preferences(
      groups: [
        club.group,
        {'id': 'weekend', 'name': 'Pazar Sabahı'},
      ],
      select: (_) async {},
      refresh: () async {},
      afterDeparture: (_) async {},
      theme: (_) {},
      child: ClubScope(
        club: owner
            ? Club(
                group: club.group,
                member: {...club.member, 'role': 'owner'},
                profile: club.profile,
                reload: club.reload,
              )
            : club,
        child: RepaintBoundary(
          key: const ValueKey('screen'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('tr', 'TR'),
            supportedLocales: const [Locale('tr', 'TR')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: abonmanTheme(brightness),
            home: page,
          ),
        ),
      ),
    );

void main() {
  setUpAll(loadTestFonts);
  test('Invitation codes can be pasted from legacy and native links', () {
    expect(inviteCode(' abonman://davet/1234abcd '), '1234ABCD');
    expect(
      inviteCode('https://example.com/davet/97c881ff?ref=abc'),
      '97C881FF',
    );
    expect(inviteCode(' a1b2c3d4 '), 'A1B2C3D4');
  });
  test('Shared invitations lead with the code and round-trip the link', () {
    final text = inviteMessage('Salı Maçı', 'A1B2C3D4');
    expect(text.split('\n')[1], 'Davet kodun: A1B2C3D4');
    expect(inviteCode(text.split('\n').last), 'A1B2C3D4');
  });
  testWidgets(
    'Sign-in validation and group creation are reachable on a phone',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(capture ? 390 : 320, 760);
      // Decode the bundled image before capturing the first sign-in frame.
      const mark = AssetImage('assets/brand/kadrodayim.png');
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      await tester.runAsync(() => precacheImage(mark, context));
      await tester.pumpWidget(preview(const AuthPage(), Brightness.dark));
      await tester.pumpAndSettle();
      expect(find.image(mark), findsOneWidget);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      await shot(tester, 'giris');
      await tester.tap(find.text('Giriş yap').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Kullanıcı adı veya e-posta adresini gir.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Yeni hesap oluştur'));
      await tester.pumpAndSettle();
      expect(
        find.text('Davet kodu veya bağlantısı (isteğe bağlı)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Davetim yok, grup kuracağım'));
      await tester.pumpAndSettle();
      expect(find.text('Yeni grubun adı'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets('Matchday on a phone in $brightness', (tester) async {
      phone(tester, const Size(390, 844));
      final names = [
        'Emre Kaya',
        'Barış Yılmaz',
        'Hakan Demir',
        'Yusuf Gür',
        'Arda Öz',
        'İlker Uslu',
        'Serhat Arı',
        'Mert Güneş',
        'Tuna Ak',
        'Alp Can',
        'Bora Şen',
      ];
      Json match(int week) => {
        'id': '$week',
        'title': 'Çarşamba maçı #$week',
        'status': week == 18 ? 'open' : 'completed',
        'team_a_name': 'Beyaz',
        'team_b_name': 'Siyah',
        'team_a_color': '#F2F6F3',
        'team_b_color': '#1C2420',
        'mvp': week == 17
            ? {
                'profiles': {'display_name': 'Emre Kaya'},
              }
            : null,
        'score_a': week == 17 ? 4 : 6,
        'score_b': week == 17 ? 2 : 5,
        'players_per_side': 7,
        'signup_opens_at': '2024-01-01T11:00:00Z',
        'kickoff_at': DateTime.utc(
          2032,
          12,
          15,
          18,
          30,
        ).subtract(Duration(days: (18 - week) * 7)).toIso8601String(),
        'venues': {'name': 'Bostancı Spor Parkı'},
        'match_registrations': [
          for (final (i, name) in names.indexed)
            {
              'member_id': '$i',
              'status': 'main',
              'queue_order': i,
              'slot_type': 'outfield',
              'group_members': {
                'profiles': {'display_name': name},
              },
            },
        ],
      };
      await tester.pumpWidget(
        preview(
          Scaffold(
            body: Column(
              children: [
                const GroupPicker(),
                Expanded(
                  child: MatchList(
                    upcoming: [match(18)],
                    recent: [match(17), match(16), match(15)],
                    refresh: () async {},
                  ),
                ),
              ],
            ),
            bottomNavigationBar: TabStrip(index: 0, onSelect: (_) {}),
          ),
          brightness,
          owner: brightness == Brightness.light,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Maçlar'), findsWidgets);
      expect(tester.takeException(), isNull);
      await shot(tester, 'maclar-${brightness.name}');
      await tester.tap(find.text('Çarşamba Ekibi'));
      await tester.pumpAndSettle();
      expect(find.text('Pazar Sabahı'), findsOneWidget);
      final owner = brightness == Brightness.light;
      expect(find.text(owner ? 'Kurucu' : 'Üye'), findsOneWidget);
      expect(find.text('Gruba katıl'), findsOneWidget);
      expect(find.text('Yeni grup kur'), findsOneWidget);
      expect(find.text('Gruptan ayrıl'), findsNothing);
      expect(find.text('Grubu sil'), findsNothing);
      await shot(tester, 'groups-${brightness.name}');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
