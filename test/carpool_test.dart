import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/matches/carpool.dart';
import 'package:abonman/matches/fixture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Json? ride;
  var failRead = false;
  final reads = <Uri>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'test',
      accessToken: () async => 'test',
      httpClient: MockClient((request) async {
        final endpoint = request.url.pathSegments.last;
        if (endpoint == 'rpc_upsert_carpool') {
          final params = jsonDecode(request.body) as Json;
          ride = {
            'id': 'ride',
            'driver_member_id': 'driver',
            'origin_area': params['p_origin_area'],
            'total_seats': params['p_total_seats'],
            'group_members': {
              'profiles': {'display_name': 'Ayşe'},
            },
            'match_carpool_riders': [],
          };
        } else if (endpoint == 'match_carpools') {
          reads.add(request.url);
          if (failRead) {
            return http.Response(
              '{"code":"PGRST201","message":"Ambiguous"}',
              300,
              request: request,
            );
          }
        } else {
          throw StateError(endpoint);
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(endpoint == 'match_carpools' ? [?ride] : ride),
          ),
          200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() {
    reads.clear();
    ride = null;
    failRead = false;
  });

  Future<void> open(WidgetTester tester, String member) async {
    await tester.pumpWidget(
      ClubScope(
        key: ValueKey(member),
        club: Club(
          group: {'id': 'group'},
          member: {'id': member},
          profile: {},
          reload: () async {},
        ),
        child: MaterialApp(
          theme: abonmanTheme(Brightness.dark),
          home: Scaffold(
            body: CarpoolPanel(
              fixture: Fixture({
                'id': 'match',
                'match_registrations': [
                  {'member_id': member, 'status': 'main'},
                ],
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yol üstü'));
    await tester.pumpAndSettle();
  }

  Future<void> share(WidgetTester tester) async {
    await tester.tap(find.text('Araçla gidiyorum'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Kadıköy');
    await tester.tap(find.text('Aracı paylaş'));
    await tester.pumpAndSettle();
  }

  testWidgets('driver and other members see the saved carpool', (tester) async {
    await open(tester, 'driver');
    await share(tester);
    expect(find.text('Kadıköy'), findsOneWidget);
    expect(find.text('Ayşe (Sen)'), findsOneWidget);
    expect(find.text('Aracımı düzenle'), findsOneWidget);
    expect(find.text('Yer al'), findsNothing);

    await open(tester, 'other');
    expect(find.text('Ayşe'), findsOneWidget);
    expect(find.text('Yer al'), findsOneWidget);
    expect(find.text('1 araç · 3 boş koltuk'), findsOneWidget);
    expect(reads, hasLength(3));
    for (final uri in reads) {
      expect(uri.queryParameters['group_id'], 'eq.group');
      expect(uri.queryParameters['match_id'], 'eq.match');
      expect(
        uri.queryParameters['select'],
        contains('group_members!match_carpools_driver_member_id_fkey('),
      );
    }
  });

  testWidgets(
    'failed refresh after sharing offers a retry, not an empty list',
    (tester) async {
      await open(tester, 'driver');
      failRead = true;
      await share(tester);
      expect(find.text('Araç listesi yenilenemedi'), findsOneWidget);
      expect(find.text('Henüz araç paylaşımı yok'), findsNothing);
      expect(find.text('Araçla gidiyorum'), findsNothing);
      failRead = false;
      await tester.tap(find.text('Tekrar dene'));
      await tester.pumpAndSettle();
      expect(find.text('Kadıköy'), findsOneWidget);
      expect(find.text('Aracımı düzenle'), findsOneWidget);
    },
  );
}
