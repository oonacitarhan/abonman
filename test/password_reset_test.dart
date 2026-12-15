import 'dart:convert';

import 'package:abonman/auth.dart';
import 'package:abonman/core.dart';
import 'package:abonman/password_reset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthFlowType, GoTrueClient;

void main() {
  Future<void> tap(WidgetTester tester, String label) async {
    final item = find.text(label).last;
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  testWidgets('Forgot password accepts only an actual email address', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const AuthPage(),
        theme: abonmanTheme(Brightness.light),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'oyuncu');
    await tap(tester, 'Şifremi unuttum');
    expect(find.text('oyuncu'), findsNothing);
    for (final invalid in ['oyuncu', 'hidden@username.abonman.invalid']) {
      await tester.enterText(find.byType(TextField), invalid);
      await tap(tester, 'Kod gönder');
      expect(find.textContaining('Kayıt olurken'), findsOneWidget);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('oyuncu'), findsOneWidget);
  });

  testWidgets(
    'Only verified recovery codes can change a password and the session stays temporary',
    (tester) async {
      tester.view.physicalSize = const Size(320, 710);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const address = 'test@example.invalid';
      const user = {'id': 'player', 'email': address};
      final requests = <http.Request>[];
      String? result;
      final client = GoTrueClient(
        url: 'https://example.invalid/auth/v1',
        autoRefreshToken: false,
        flowType: AuthFlowType.implicit,
        httpClient: MockClient((req) async {
          requests.add(req);
          http.Response reply(Json data, [int status = 200]) => http.Response(
            jsonEncode(data),
            status,
            headers: {'content-type': 'application/json'},
          );
          switch (req.url.pathSegments.last) {
            case 'recover':
              return reply({});
            case 'verify':
              if (jsonDecode(req.body)['token'] != '12345678') {
                return reply({
                  'error_code': 'otp_expired',
                  'msg': 'Invalid code',
                }, 403);
              }
              return reply({
                'access_token': 'test-session',
                'token_type': 'bearer',
                'refresh_token': 'test-refresh',
                'user': user,
              });
            case 'user':
              return reply(user);
            case 'logout':
              return reply({});
            default:
              throw StateError('Unexpected request ${req.url.path}');
          }
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: abonmanTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await push<String>(
                    context,
                    PasswordResetPage(
                      initialEmail: 'TEST@example.invalid',
                      createClient: () => client,
                    ),
                  );
                },
                child: const Text('Sıfırla'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, 'Sıfırla');
      await tap(tester, 'Kod gönder');
      expect(jsonDecode(requests.single.body)['email'], address);
      expect(find.textContaining('Tekrar kod gönder ('), findsOneWidget);
      await tester.enterText(find.byType(TextField), '999999');
      await tap(tester, 'Kodu doğrula');
      expect(find.textContaining('Kod hatalı'), findsOneWidget);
      expect(client.currentSession, isNull);
      await tester.enterText(find.byType(TextField), '12345678');
      await tap(tester, 'Kodu doğrula');
      expect(jsonDecode(requests.last.body)['type'], 'recovery');
      expect(jsonDecode(requests.last.body)['email'], address);
      expect(find.text('Yeni şifre belirle'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'a-strong-new-pass');
      await tap(tester, 'Şifreyi değiştir');
      expect(find.text('Şifreler eşleşmiyor.'), findsOneWidget);
      expect(requests.where((r) => r.method == 'PUT'), isEmpty);
      await tester.enterText(find.byType(TextField).last, 'a-strong-new-pass');
      await tap(tester, 'Şifreyi değiştir');
      final change = requests.singleWhere((r) => r.method == 'PUT');
      expect(change.headers['Authorization'], 'Bearer test-session');
      expect(jsonDecode(change.body)['password'], 'a-strong-new-pass');
      expect(result, address);
      expect(client.currentSession, isNull);
      expect(requests.last.url.path, '/auth/v1/logout');
      expect(tester.takeException(), isNull);
    },
  );
}
