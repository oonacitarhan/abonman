import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/main.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FlutterAuthClientOptions, Supabase;

void main() {
  const user = {
    'id': 'player',
    'aud': 'authenticated',
    'created_at': '2026-01-01T00:00:00Z',
  };
  final profile = <String, dynamic>{
    'id': user['id'],
    'display_name': 'Deniz Kaya',
    'player_setup_complete': false,
  };
  Json? signup;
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
      httpClient: MockClient((request) async {
        Response json(Object data) => Response.bytes(
          utf8.encode(jsonEncode(data)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
        switch (request.url.pathSegments.last) {
          case 'password-register':
            signup = jsonDecode(utf8.decode(request.bodyBytes)) as Json;
            String part(Json data) => base64Url
                .encode(utf8.encode(jsonEncode(data)))
                .replaceAll('=', '');
            final header = part({'alg': 'HS256', 'typ': 'JWT'});
            final payload = part({'sub': user['id'], 'exp': 4102444800});
            return json({
              'status': 'no_group',
              'session': {
                'access_token': '$header.$payload.Zml4dHVyZQ',
                'refresh_token': 'fixture',
              },
            });
          case 'user':
            return json(user);
          case 'group_members':
            return json([]);
          case 'profiles':
            expect(request.url.queryParameters['id'], 'eq.player');
            if (request.method == 'PATCH') {
              profile.addAll(
                jsonDecode(utf8.decode(request.bodyBytes)) as Json,
              );
            }
            return json(profile);
          default:
            throw StateError('Unexpected request ${request.url}');
        }
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  testWidgets(
    'Sign up, set up a profile and reach account deletion without a group',
    (tester) async {
      const links = EventChannel('com.llfbandit.app_links/events');
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        links,
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(Abonman(prefs));
      await tester.pumpAndSettle();
      await tap('Yeni hesap oluştur');
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Deniz Kaya');
      await tester.enterText(fields.at(1), 'deniz');
      await tester.enterText(
        find.widgetWithText(TextField, 'Şifre'),
        'fixture',
      );
      final submit = find.text('Hesap oluştur').last;
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      // Supabase encodes and decodes function calls in a separate isolate.
      for (var i = 0; i < 100 && db.auth.currentSession == null; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
      expect(signup, isNotNull);
      expect(signup!.containsKey('inviteCode'), isFalse);
      expect(signup!.containsKey('groupName'), isFalse);
      expect(find.text('Oyuncu profilin'), findsOneWidget);
      await tap('Hesabımı sil');
      expect(find.text('Mevcut şifren'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap('Fotoğraf ekle');
      expect(find.text('Fotoğraf seç'), findsOneWidget);
      // ActionButton keeps a progress indicator running while the source sheet is up.
      await tester.tap(find.text('Fotoğraf seç'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Galeri'), findsOneWidget);
      expect(find.text('Kamera'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap('Forvet');
      await tap('Sağ');
      await tester.enterText(find.byType(TextFormField), '10');
      await tap('Profili tamamla');
      expect(profile['positions'], ['FOR']);
      expect(profile['dominant_foot'], 'Sağ');
      expect(profile['shirt_number'], 10);
      expect(profile['player_setup_complete'], isTrue);
      expect(find.text('Henüz bir grubun yok'), findsOneWidget);
      expect(find.text('Gruba katıl'), findsOneWidget);
      expect(find.text('Yeni grup kur'), findsOneWidget);
      await tap('Hesabımı sil');
      expect(find.text('Mevcut şifren'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
