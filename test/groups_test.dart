import 'dart:convert';

import 'package:abonman/core.dart';
import 'package:abonman/management/groups.dart';
import 'package:abonman/people/people.dart';
import 'package:abonman/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FlutterAuthClientOptions, Supabase;

void main() {
  const name = 'Çarşamba Ekibi';
  final calls = <(String, Json)>[];
  String? selected, removed;
  int refreshes = 0;
  bool reject = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        persistSession: false,
      ),
      httpClient: MockClient((req) async {
        calls.add((
          req.url.pathSegments.last,
          jsonDecode(utf8.decode(req.bodyBytes)) as Json,
        ));
        if (reject) {
          return Response.bytes(
            utf8.encode(
              jsonEncode({
                'code': 'P0001',
                'message': 'Maçın kadrosu kilitlendi.',
              }),
            ),
            400,
            request: req,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return Response('', 204, request: req);
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() {
    calls.clear();
    selected = removed = null;
    refreshes = 0;
    reject = false;
  });

  Future<void> open(
    WidgetTester tester,
    String role, {
    String title = name,
  }) async {
    final club = Club(
      group: {'id': 'first', 'name': title},
      member: {'id': 'm', 'role': role},
      profile: {},
      reload: () async {},
    );
    await tester.pumpWidget(
      Preferences(
        groups: [
          club.group,
          {'id': 'other', 'name': 'Pazar Sabahı'},
        ],
        select: (id) async {
          selected = id;
        },
        refresh: () async {
          refreshes++;
        },
        afterDeparture: (id) async {
          removed = id;
        },
        theme: (_) {},
        child: ClubScope(
          club: club,
          child: MaterialApp(
            theme: abonmanTheme(Brightness.dark),
            home: const Scaffold(body: GroupPicker()),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Grup değiştir'));
    await tester.pumpAndSettle();
    expect(find.text('Gruplarım'), findsOneWidget);
    expect(refreshes, 1);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('switch from the title without mutating any membership', (
    tester,
  ) async {
    await open(tester, 'member');
    await tap(tester, 'Pazar Sabahı');
    expect(selected, 'other');
    expect(removed, isNull);
    expect(calls, isEmpty);
    expect(find.text('Gruplarım'), findsNothing);
  });

  testWidgets('long titles, joining and creating fit a small screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await open(
      tester,
      'member',
      title: 'Çarşamba Akşamları Çengelköy Halı Saha Ekibi',
    );
    await tap(tester, 'Gruba katıl');
    expect(find.text('Davet kodu veya bağlantısı'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GroupPicker));
    await tester.pumpAndSettle();
    await tap(tester, 'Yeni grup kur');
    expect(find.text('Grup adı'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> openProfile(
    WidgetTester tester,
    String role, {
    String title = name,
  }) async {
    final club = Club(
      group: {'id': 'first', 'name': title},
      member: {'id': 'm', 'role': role},
      profile: {'display_name': 'Deniz'},
      reload: () async {},
    );
    await tester.pumpWidget(
      Preferences(
        groups: [
          club.group,
          {'id': 'other', 'name': 'Pazar Sabahı'},
        ],
        select: (id) async {
          selected = id;
        },
        refresh: () async {
          refreshes++;
        },
        afterDeparture: (id) async {
          removed = id;
        },
        theme: (_) {},
        child: ClubScope(
          club: club,
          child: MaterialApp(
            theme: abonmanTheme(Brightness.dark),
            home: const Scaffold(body: ProfilePage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('GroupPicker stays clean without destructive group actions', (
    tester,
  ) async {
    await open(tester, 'owner');
    expect(find.text('Kurucu'), findsOneWidget);
    expect(find.text('Gruba katıl'), findsOneWidget);
    expect(find.text('Yeni grup kur'), findsOneWidget);
    expect(find.text('Gruptan ayrıl'), findsNothing);
    expect(find.text('Grubu sil'), findsNothing);
    expect(find.text('Kuruculuğu devret'), findsNothing);
  });

  testWidgets('a failed departure keeps the current group and permits retry', (
    tester,
  ) async {
    await openProfile(tester, 'admin');
    expect(find.text('Grubu sil'), findsNothing);
    await tap(tester, 'Gruptan ayrıl');
    expect(find.text('Yönetici yetkin sona erecek.'), findsOneWidget);
    expect(calls, isEmpty);
    reject = true;
    await tap(tester, 'Gruptan ayrıl');
    expect(find.text('Maçın kadrosu kilitlendi.'), findsOneWidget);
    expect(removed, isNull);
    reject = false;
    await tap(tester, 'Gruptan ayrıl');
    expect(calls.last.$1, 'rpc_leave_group');
    expect(calls.last.$2, {'p_group_id': 'first'});
    expect(removed, 'first');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets(
    'only the owner sees deletion and must type the current group name',
    (tester) async {
      await openProfile(tester, 'owner');
      expect(find.text('Gruptan ayrıl'), findsNothing);
      await tester.ensureVisible(find.text('Kuruculuğu devret'));
      expect(find.text('Kuruculuğu devret'), findsOneWidget);
      await tap(tester, 'Grubu sil');
      final confirm = find.widgetWithText(FilledButton, 'Grubu sil');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'Pazar Sabahı');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(calls, isEmpty);
      await tester.enterText(find.byType(TextField), name);
      await tester.pump();
      await tap(tester, 'Grubu sil');
      expect(calls.single.$1, 'rpc_delete_group');
      expect(calls.single.$2, {'p_group_id': 'first', 'p_confirm_name': name});
      expect(removed, 'first');
      expect(find.byType(AlertDialog), findsNothing);
    },
  );
}
