import 'dart:async';
import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/matches/fee_ledger.dart';
import 'package:abonman/matches/fixture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'screenshots.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <Json>[];
  var refreshes = 0;
  var reject = false;
  Completer<void>? pending;
  late List<Json> registrations;

  setUpAll(() async {
    await loadTestFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'test',
      accessToken: () async => 'test',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/rpc/rpc_toggle_fee_paid');
        final params = jsonDecode(request.body) as Json;
        calls.add(params);
        await pending?.future;
        if (reject) {
          return Response.bytes(
            utf8.encode(
              '{"code":"P0001","message":"Bu maçta saha hesabı kapalı."}',
            ),
            400,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return Response('{}', 200, request: request);
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  setUp(() {
    calls.clear();
    refreshes = 0;
    pending = null;
    reject = false;
    const names = [
      'Emre Kaya',
      'Ayşe Yılmaz',
      'Bora Akın',
      'Yusuf Gür',
      'Mert Can',
    ];
    registrations = [
      for (final (i, name) in names.indexed)
        {
          'member_id': 'm$i',
          'status': i == 4 ? 'waitlist' : 'main',
          'queue_order': i,
          'was_keeper': i == 3,
          'fee_paid': i == 0,
          'group_members': {
            'profiles': {'display_name': name},
          },
        },
    ];
  });

  Future<void> open(
    WidgetTester tester, {
    String member = 'm1',
    String role = 'member',
    double width = 390,
    double scale = 1,
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final club = Club(
      group: {
        'id': 'group',
        'settings': {
          'feature_toggles': {'fee_ledger': true},
          'fee_iban': 'TR00 0000 0000 0000 0000 0000 00',
          'fee_recipient': 'Emre Kaya',
        },
      },
      member: {'id': member, 'role': role},
      profile: {},
      reload: () async {},
    );
    await tester.pumpWidget(
      ClubScope(
        club: club,
        child: RepaintBoundary(
          key: const ValueKey('screen'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: abonmanTheme(brightness),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: FeeLedgerPanel(
                          fixture: Fixture({
                            'id': 'match',
                            'group_id': club.id,
                            'status': 'completed',
                            'fee_total': 900,
                            'gk_fee_exempt': true,
                            'match_registrations': registrations,
                          }),
                          refresh: () async {
                            refreshes++;
                            final params = calls.last;
                            final item = registrations.singleWhere(
                              (r) => r['member_id'] == params['p_member_id'],
                            );
                            setState(() {
                              item['fee_paid'] = params['p_paid'];
                              item['fee_self_reported'] =
                                  !club.isAdmin && params['p_paid'] == true;
                            });
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Saha hesabı'));
    await tester.pumpAndSettle();
  }

  testWidgets('a player reports their payment and can withdraw it', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('1/3 ödedi'), findsOneWidget);
    expect(find.text('300 ₺ / kişi'), findsOneWidget);
    expect(find.text('Toplam 900 ₺'), findsOneWidget);
    expect(find.text('Ayşe Yılmaz · Sen'), findsOneWidget);
    expect(find.text('Düzenle'), findsNothing);
    expect(find.textContaining('Ödemeyenleri hatırlat'), findsNothing);
    await tester.tap(find.text('Bekliyor').last);
    await tester.tap(find.text('Ödedi'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await shot(tester, 'saha-hesabi');

    await tester.tap(find.text('Ödedim'));
    await tester.pumpAndSettle();
    expect(calls.single, {
      'p_match_id': 'match',
      'p_member_id': 'm1',
      'p_paid': true,
    });
    expect(find.text('2/3 ödedi'), findsOneWidget);
    expect(find.text('Ödediğini bildirdin.'), findsOneWidget);
    expect(find.text('Ödedim'), findsNothing);
    await shot(tester, 'saha-hesabi-bildirim');

    await tester.tap(find.text('Geri al'));
    await tester.pumpAndSettle();
    expect(calls.last, {
      'p_match_id': 'match',
      'p_member_id': 'm1',
      'p_paid': false,
    });
    expect(refreshes, 2);
    expect(find.text('1/3 ödedi'), findsOneWidget);
    expect(find.text('Ödedim'), findsOneWidget);
  });

  testWidgets(
    'a pending request prevents duplicates and an error allows retry',
    (tester) async {
      await open(tester);
      pending = Completer<void>();
      reject = true;
      await tester.tap(find.text('Ödedim'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.text('Ödedim'));
      pending!.complete();
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      expect(refreshes, 0);
      expect(find.text('Bu maçta saha hesabı kapalı.'), findsOneWidget);
      reject = false;
      await tester.tap(find.text('Ödedim'));
      await tester.pumpAndSettle();
      expect(refreshes, 1);
      expect(find.text('Geri al'), findsOneWidget);
    },
  );

  for (final (member, reason) in [
    ('m0', 'an organizer recorded the payment'),
    ('m3', 'the goalkeeper is exempt'),
    ('m4', 'the member is on the waitlist'),
    ('absent', 'the member is not registered'),
  ]) {
    testWidgets('no payment action when $reason', (tester) async {
      await open(tester, member: member);
      expect(find.text('Ödedim'), findsNothing);
      expect(find.text('Geri al'), findsNothing);
      if (member == 'm0') {
        expect(find.text('Yönetici ödemeni kaydetti.'), findsOneWidget);
      }
    });
  }

  testWidgets('admins can correct a report and mark another player', (
    tester,
  ) async {
    registrations[0]['fee_self_reported'] = true;
    await open(
      tester,
      member: 'absent',
      role: 'admin',
      brightness: Brightness.light,
    );
    expect(find.text('Kendisi bildirdi'), findsOneWidget);
    expect(find.text('Düzenle'), findsOneWidget);
    expect(find.text('Ödemeyenleri hatırlat (2)'), findsOneWidget);
    await shot(tester, 'saha-hesabi-yonetici');
    await tester.tap(find.text('Ödedi'));
    await tester.pumpAndSettle();
    expect(find.text('Kendisi bildirdi'), findsNothing);
    await tester.tap(find.text('Bekliyor').last);
    await tester.pumpAndSettle();
    expect(calls, [
      {'p_match_id': 'match', 'p_member_id': 'm0', 'p_paid': false},
      {'p_match_id': 'match', 'p_member_id': 'm2', 'p_paid': true},
    ]);
  });

  for (final width in [320.0, 1080.0]) {
    testWidgets('payment action fits at $width with larger text', (
      tester,
    ) async {
      await open(tester, width: width, scale: 1.5);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Ödedim'));
      await tester.tap(find.text('Ödedim'));
      await tester.pumpAndSettle();
      expect(find.text('Geri al'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (width == 320) await shot(tester, 'saha-hesabi-dar');
    });
  }
}
