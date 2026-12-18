import 'dart:convert';

import 'package:abonman/blocks.dart';
import 'package:abonman/core.dart';
import 'package:abonman/people/people.dart';
import 'package:abonman/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FlutterAuthClientOptions, Supabase;

import 'screenshots.dart';

const _blocked = {
  'blocked_id': 'u2',
  'blocked_name': 'Mert Aydın',
  'member_ids': ['m2', 'other-group-member'],
};

Json _player(String id, String user, String name) => {
  'member_id': id,
  'user_id': user,
  'display_name': name,
  'username': name.split(' ').first.toLowerCase(),
  'avatar_url': null,
  'primary_position': 'ORT',
  'positions': ['ORT'],
  'role': 'member',
  'is_guest': false,
  'overall': 7,
  'vote_count': 3,
  'pace': 7,
  'shooting': 7,
  'passing': 7,
  'defending': 7,
  'physical': 7,
  'avg_rating': 7,
  'mvps': 0,
  'rating_form': [],
  'recent_form': [],
  'matches_played': 1,
  'assists': 0,
  'goals': 0,
  'wins': 1,
  'draws': 0,
  'losses': 0,
  'win_rate': 100,
  'attendance_rate': 100,
  'late_cancels': 0,
  'no_shows': 0,
};

void main() {
  final players = [
    _player('m1', 'u1', 'Deniz Kaya'),
    _player('m2', 'u2', 'Mert Aydın'),
  ];
  final calls = <(String, Json)>[];

  setUpAll(() async {
    await loadTestFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        persistSession: false,
      ),
      httpClient: BlockClient(
        MockClient((request) async {
          final name = request.url.pathSegments.last;
          if (name.contains('block')) {
            calls.add((
              name,
              request.body.isEmpty ? {} : jsonDecode(request.body) as Json,
            ));
          }
          final Object? data = switch (name) {
            'rpc_block_member' => [_blocked],
            'rpc_unblock_user' => [],
            'rpc_get_roster_form' => players,
            'rpc_get_field_cards' => [
              for (final p in players)
                if (request.url.queryParameters['member_id'] case final filter
                    when filter == null || filter == 'eq.${p['member_id']}')
                  p,
            ],
            'rpc_get_leaderboard' => {
              'completed_matches_count': 1,
              'players': players,
              'duos': [],
            },
            'seasons' || 'matches' => [],
            _ => null,
          };
          return Response.bytes(
            utf8.encode(jsonEncode(data)),
            200,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
    );
  });
  setUp(() {
    blocks.replace([]);
    calls.clear();
  });
  tearDownAll(() => Supabase.instance.dispose());

  test('hides the blocked player in every response shape', () {
    blocks.replace([_blocked]);
    final hidden = blocks.hide({
      'id': 'match',
      'mvp': {
        'id': 'm2',
        'profiles': {'display_name': 'Mert Aydın'},
      },
      'match_registrations': [
        {
          'member_id': 'm2',
          'status': 'main',
          'group_members': {
            'guest_name': null,
            'profiles': {
              'display_name': 'Mert Aydın',
              'username': 'mert',
              'avatar_url': 'https://example.invalid/m2.jpg',
              'shirt_number': 8,
            },
          },
        },
        {
          'member_id': 'm1',
          'group_members': {
            'profiles': {'display_name': 'Deniz Kaya', 'username': 'deniz'},
          },
        },
      ],
      'duos': [
        {
          'member_a_id': 'm1',
          'member_a_name': 'Deniz Kaya',
          'member_b_id': 'm2',
          'member_b_name': 'Mert Aydın',
        },
      ],
      'cancel': {
        'promoted_member_id': 'm2',
        'promoted_display_name': 'Mert Aydın',
      },
    }) as Json;
    final text = jsonEncode(hidden);
    expect(text, isNot(contains('Mert')));
    expect(text, isNot(contains('m2.jpg')));
    expect(text, isNot(contains('"mert"')));
    final regs = (hidden['match_registrations'] as List).cast<Json>();
    expect(playerName(regs.first['group_members']), BlockList.label);
    expect(regs.first['status'], 'main');
    expect(regs.first['group_members']['profiles']['shirt_number'], 8);
    expect(playerName(regs.last['group_members']), 'Deniz Kaya');
    expect(regs.last['group_members']['profiles']['username'], 'deniz');
    expect(hidden['duos'][0]['member_a_name'], 'Deniz Kaya');
  });

  test('hides the name inside squad log sentences', () {
    blocks.replace([_blocked]);
    String log(String message, {String? actor, String? target, Json? data}) =>
        (blocks.hide({
          'message_tr': message,
          'actor_member_id': actor,
          'target_member_id': target,
          'metadata': data ?? {},
        }) as Json)['message_tr'];
    expect(
      log('Deniz çekildi → Mert Aydın Asil Kadroya geçti.', target: 'm2'),
      'Deniz çekildi → ${BlockList.label} Asil Kadroya geçti.',
    );
    expect(
      log('Mert Aydın çekildi.', data: {'cancelled_member_id': 'm2'}),
      '${BlockList.label} çekildi.',
    );
    // Renamed since the event: the old name must not show either.
    expect(log('Eski Adı çekildi.', actor: 'm2'), isNot(contains('Eski Adı')));
    expect(log('Deniz Kaya katıldı.', actor: 'm1'), 'Deniz Kaya katıldı.');
  });

  testWidgets('block from the player card, then unblock from the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Like the app shell: a changed block list gives the tabs a new club.
    late StateSetter rebuild;
    late Club club;
    late Club Function() load;
    load = () => Club(
      group: {'id': 'group', 'name': 'Salı Ekibi'},
      member: {'id': 'm1', 'role': 'member', 'user_id': 'u1'},
      profile: players.first,
      reload: () async => rebuild(() => club = load()),
    );
    club = load();
    var tab = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return Preferences(
            groups: [club.group],
            select: (_) async {},
            refresh: club.reload,
            afterDeparture: (_) async {},
            theme: (_) {},
            child: ClubScope(
              club: club,
              child: RepaintBoundary(
                key: const ValueKey('screen'),
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: abonmanTheme(Brightness.dark),
                  home: Scaffold(
                    body: KeyedSubtree(
                      key: ValueKey(club),
                      child: tab == 0
                          ? const RosterPage()
                          : const ProfilePage(),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    Future<void> openMenu(String player) async {
      await tester.tap(find.text(player));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Bildir veya engelle'));
      await tester.pumpAndSettle();
    }

    await openMenu('Mert Aydın');
    expect(find.text('Oyuncuyu bildir'), findsOneWidget);
    await shot(tester, 'block-menu');
    await tester.tap(find.text('Oyuncuyu engelle'));
    await tester.pumpAndSettle();
    expect(find.text('Mert Aydın engellensin mi?'), findsOneWidget);
    await shot(tester, 'block-confirm');
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.tap(find.byTooltip('Bildir veya engelle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oyuncuyu engelle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();
    expect(calls.single.$1, 'rpc_block_member');
    expect(calls.single.$2, {'p_member_id': 'm2'});
    expect(find.byType(PlayerPage), findsNothing);
    expect(find.text('Mert Aydın'), findsNothing);
    expect(find.text(BlockList.label), findsOneWidget);
    expect(find.text('Deniz Kaya · Sen'), findsOneWidget);
    await shot(tester, 'block-roster');

    await openMenu(BlockList.label);
    expect(find.text('Oyuncuyu engelle'), findsNothing);
    await tester.tap(find.text('Engeli yönet'));
    await tester.pumpAndSettle();
    expect(find.text('Mert Aydın'), findsOneWidget);
    await shot(tester, 'block-list');
    await tester.tap(find.text('Engeli kaldır'));
    await tester.pumpAndSettle();
    expect(calls.last.$1, 'rpc_unblock_user');
    expect(calls.last.$2, {'p_user_id': 'u2'});
    expect(find.text('Engellediğin kimse yok'), findsOneWidget);

    rebuild(() => tab = 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Engellenen oyuncular'));
    await tester.tap(find.text('Engellenen oyuncular'));
    await tester.pumpAndSettle();
    expect(find.text('Engellediğin kimse yok'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
