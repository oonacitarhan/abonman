import 'dart:convert';

import 'package:abonman/recovery.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Recovery? parse(String fragment) =>
      Recovery.parse(Uri.parse('https://abonman.vercel.app/#$fragment'));

  test('only accepts explicit recovery fragments', () {
    expect(parse('type=signup&token_hash=test'), isNull);
    expect(parse('type=recovery')!.valid, isFalse);
    expect(parse('type=recovery&access_token=x&token_hash=y')!.valid, isFalse);
    expect(parse('error_code=otp_expired')!.valid, isFalse);
    expect(
      parse('type=recovery&access_token=x&refresh_token=y')!.valid,
      isTrue,
    );
  });

  test('verify once on submission and retry a rejected password', () async {
    final recovery = parse('type=recovery&token_hash=test')!;
    final calls = <String>[];
    final client = MockClient((req) async {
      calls.add(req.url.path);
      if (req.url.path.endsWith('/verify')) {
        expect(jsonDecode(req.body), {
          'token_hash': 'test',
          'type': 'recovery',
        });
        return http.Response('{"access_token":"isolated"}', 200);
      }
      expect(req.headers['authorization'], 'Bearer isolated');
      return http.Response('{}', calls.length == 2 ? 422 : 200);
    });
    await expectLater(
      recovery.submit('abc123', client: client),
      throwsFormatException,
    );
    await recovery.submit('new-secret', client: client);
    expect(calls, [
      '/auth/v1/verify',
      '/auth/v1/user',
      '/auth/v1/user',
      '/auth/v1/logout',
    ]);
    expect(recovery.valid, isFalse);
  });

  test('expired token never sends a password', () async {
    final recovery = parse('type=recovery&token_hash=expired')!;
    await expectLater(
      recovery.submit(
        'secret',
        client: MockClient((req) async {
          expect(req.url.path, '/auth/v1/verify');
          expect(req.body, isNot(contains('secret')));
          return http.Response('{}', 403);
        }),
      ),
      throwsFormatException,
    );
  });
}
