import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/main.dart';
import 'package:abonman/people/people.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FlutterAuthClientOptions, Supabase;

void main() {
  const profile = {
    'id': 'me',
    'display_name': 'Deniz',
    'player_setup_complete': true,
  };
  final groups = {'a': 'Salı Akşamı', 'b': 'Pazar Sabahı'};
  final rosterRequests = <String>[];
  late SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        persistSession: false,
      ),
      httpClient: MockClient((req) async {
        Response json(Object data) => Response.bytes(
          utf8.encode(jsonEncode(data)),
          200,
          request: req,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
        final action = req.url.pathSegments.last;
        switch (action) {
          case 'token':
            return json({
              'access_token': 'fixture',
              'refresh_token': 'fixture',
              'token_type': 'bearer',
              'user': {
                'id': 'me',
                'aud': 'authenticated',
                'created_at': '2026-01-01T00:00:00Z',
              },
            });
          case 'group_members':
            return json([
              for (final entry in groups.entries)
                {
                  'group_id': entry.key,
                  'id': 'member-${entry.key}',
                  'user_id': 'me',
                  'role': entry.key == 'a' ? 'owner' : 'member',
                  'groups': {'id': entry.key, 'name': entry.value},
                  'profiles': profile,
                },
            ]);
          case 'profiles':
            return json(profile);
          case 'matches':
            return json([]);
          case 'rpc_get_roster_form':
            rosterRequests.add(jsonDecode(req.body)['p_group_id']);
            return json([]);
          case 'rpc_delete_group':
          case 'rpc_leave_group':
            groups.remove(jsonDecode(req.body)['p_group_id']);
            return Response('', 204, request: req);
          default:
            throw StateError('Unexpected request ${req.url}');
        }
      }),
    );
    await db.auth.signInWithPassword(
      email: 'player@fixture.invalid',
      password: 'fixture',
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  testWidgets(
    'switch on Kadro, leave, then delete the last group without signing out',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('com.llfbandit.app_links/events'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(Abonman(prefs));
      await tester.pumpAndSettle();
      await tap('Kadro');
      await tap('Salı Akşamı');
      await tap('Pazar Sabahı');
      expect(find.byType(RosterPage), findsOneWidget);
      expect(rosterRequests, ['a', 'b']);
      expect(prefs.getString('group.me'), 'b');
      await tap('Pazar Sabahı');
      await tap('Gruptan ayrıl');
      await tap('Gruptan ayrıl');
      expect(find.text('Salı Akşamı'), findsOneWidget);
      expect(prefs.getString('group.me'), 'a');
      await tap('Salı Akşamı');
      await tap('Grubu sil');
      await tester.enterText(find.byType(TextField), 'Salı Akşamı');
      await tester.pumpAndSettle();
      await tap('Grubu sil');
      expect(find.text('Henüz bir grubun yok'), findsOneWidget);
      expect(prefs.getString('group.me'), isNull);
      expect(db.auth.currentUser?.id, 'me');
      expect(tester.takeException(), isNull);
      // Complete the Realtime close timeout on the widget test's fake clock.
      final closed = db.realtime.disconnect();
      await tester.pump(const Duration(seconds: 7));
      await closed;
    },
  );
}
