import 'dart:convert';

import 'package:abonman/admin.dart';
import 'package:abonman/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final writes = <http.Request>[];
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('tr_TR');
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'test',
      accessToken: () async => 'test',
      httpClient: MockClient((request) async {
        final table = request.url.pathSegments.last;
        Object response = [];
        if (request.method != 'GET') {
          writes.add(request);
          response = {'id': 'group'};
        } else if (table == 'group_members') {
          response = [
            {
              'id': 'other',
              'role': 'member',
              'user_id': 'user',
              'is_guest': false,
              'profiles': {'display_name': 'İsmail Kaya'},
            },
            {
              'id': 'guest',
              'is_guest': true,
              'guest_name': 'Can',
              'guest_position': 'ORT',
            },
          ];
        } else if (table == 'venues') {
          response = [
            {'id': 'pitch', 'name': 'Kuzey Hali'},
          ];
        } else if (table == 'seasons') {
          response = [
            {
              'id': 'season',
              'name': 'Sezon 1',
              'is_active': true,
              'start_date': '2026-05-19',
              'end_date': '2027-02-03',
            },
          ];
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(response)),
          200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  Future<void> open(WidgetTester tester, {String role = 'owner'}) async {
    writes.clear();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ClubScope(
        club: Club(
          group: {
            'id': 'group',
            'name': 'Salı Ekibi',
            'invite_code': '123456AB',
            'signups_enabled': true,
            'updated_at': '2026-01-01T10:00:00Z',
          },
          member: {'id': 'self', 'role': role},
          profile: {},
          reload: () async {},
        ),
        child: MaterialApp(
          theme: abonmanTheme(Brightness.dark),
          home: const AdminPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final element = find.text(label).last;
    await tester.ensureVisible(element);
    await tester.pumpAndSettle();
    await tester.tap(element);
    await tester.pumpAndSettle();
  }

  testWidgets('member cannot see administrative actions', (tester) async {
    await open(tester, role: 'member');
    expect(find.text('Yönetici yetkisi gerekiyor.'), findsOneWidget);
    expect(find.text('Daveti paylaş'), findsNothing);
  });

  testWidgets(
    'roles, guest merge and cancellation require an explicit choice',
    (tester) async {
      await open(tester);
      await tap(tester, 'Üyeler ve misafirler');
      expect(find.text('İsmail Kaya'), findsOneWidget);
      await tester.tap(find.byTooltip('Yetkileri düzenle'));
      await tester.pumpAndSettle();
      await tap(tester, 'Kuruculuğu devret');
      await tap(tester, 'Vazgeç');
      await tap(tester, 'Misafirler (1)');
      await tester.tap(find.byTooltip('Misafiri yönet'));
      await tester.pumpAndSettle();
      await tap(tester, 'Üyeyle birleştir');
      await tap(tester, 'İsmail Kaya');
      await tap(tester, 'Vazgeç');
      expect(writes, isEmpty);
    },
  );

  for (final role in ['owner', 'admin']) {
    testWidgets('$role removes a player only after confirming', (tester) async {
      await open(tester, role: role);
      await tap(tester, 'Üyeler ve misafirler');
      await tester.tap(find.byTooltip('Yetkileri düzenle'));
      await tester.pumpAndSettle();
      expect(
        find.text('Kuruculuğu devret'),
        role == 'owner' ? findsOneWidget : findsNothing,
      );
      await tap(tester, 'Gruptan çıkar');
      expect(find.text('Gruptan çıkarılsın mı?'), findsOneWidget);
      await tap(tester, 'Vazgeç');
      expect(writes, isEmpty);
      await tester.tap(find.byTooltip('Yetkileri düzenle'));
      await tester.pumpAndSettle();
      await tap(tester, 'Gruptan çıkar');
      await tap(tester, 'Çıkar');
      final call = writes.single;
      expect(call.url.path, endsWith('/rpc/rpc_remove_group_member'));
      expect(jsonDecode(call.body), {'p_member_id': 'other'});
    });
  }

  testWidgets(
    'group defaults preserve feature flags and post only to the active group',
    (tester) async {
      await open(tester);
      await tap(tester, 'Grup ayarları');
      await tester.tap(find.byTooltip('Artır'));
      await tester.pumpAndSettle();
      expect(find.text('8v8'), findsOneWidget);
      await tap(tester, 'Ayarları kaydet');
      expect(writes.single.url.queryParameters['id'], 'eq.group');
      final settings = jsonDecode(writes.single.body)['settings'];
      expect(settings['players_per_side'], 8);
      expect(settings['feature_toggles']['voting'], true);
    },
  );

  testWidgets('Admins can revise cross-year dates and leave the end open', (
    tester,
  ) async {
    await open(tester, role: 'admin');
    await tap(tester, 'Sezonlar');
    await tap(tester, 'Sezon 1');
    expect(find.text('Başlangıç · 19 Mayıs 2026'), findsOneWidget);
    expect(find.text('Bitiş · 3 Şubat 2027'), findsOneWidget);
    await tap(tester, 'Bitiş tarihini kaldır');
    await tap(tester, 'Kaydet');
    expect(writes.single.url.queryParameters['group_id'], 'eq.group');
    expect(writes.single.url.queryParameters['id'], 'eq.season');
    final data = jsonDecode(writes.single.body);
    expect(data['start_date'], '2026-05-19');
    expect(data.containsKey('end_date'), true);
    expect(data['end_date'], isNull);
    expect(data['is_active'], true);
  });

  for (final (section, action, item) in [
    ('Sahalar', 'Saha ekle', 'Kuzey Hali'),
    ('Sezonlar', 'Sezon ekle', 'Sezon 1'),
  ]) {
    testWidgets('$section editor opens on a narrow phone', (tester) async {
      await open(tester);
      await tap(tester, section);
      expect(find.text(item), findsOneWidget);
      await tap(tester, action);
      expect(find.text('Kaydet'), findsOneWidget);
      expect(writes, isEmpty);
    });
  }
}
