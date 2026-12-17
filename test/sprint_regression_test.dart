import 'dart:io';

import 'package:abonman/core.dart';
import 'package:abonman/game/balance.dart';
import 'package:abonman/people/data.dart';
import 'package:abonman/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('P0 Regression lock: multiple goalkeepers with empty stars', () {
    List<Footballer> squadWithKeepers({
      required int keepers,
      required int outfield,
    }) {
      return [
        for (int i = 0; i < keepers; i++)
          Footballer.fromCard(
            {'id': 'gk-$i', 'member_id': 'mgk-$i', 'slot_type': 'gk'},
            {
              'primary_position': 'KL',
              'positions': ['KL'],
            },
            'Kaleci $i',
          ),
        for (int i = 0; i < outfield; i++)
          Footballer.fromCard(
            {'id': 'of-$i', 'member_id': 'mof-$i', 'slot_type': 'outfield'},
            {
              'primary_position': ['DEF', 'ORT', 'FOR'][i % 3],
              'positions': [
                ['DEF', 'ORT', 'FOR'][i % 3],
              ],
              'overall': 6 + (i % 4),
              'pace': 6 + (i % 3),
              'shooting': 5 + (i % 4),
              'passing': 6 + (i % 4),
              'defending': 5 + (i % 5),
              'physical': 6 + (i % 3),
            },
            'Saha $i',
          ),
      ];
    }

    test('formation() handles 3 and 4 goalkeepers without StateError', () {
      for (final gkCount in [3, 4]) {
        final team = squadWithKeepers(keepers: gkCount, outfield: 4);
        for (final gk in team.take(gkCount)) {
          expect(gk.keeper, isTrue);
          expect(gk.stars, isEmpty);
        }
        for (final side in ['A', 'B']) {
          final slots = formation(team, side);
          expect(slots, hasLength(team.length));
          expect(slots.values.toSet(), hasLength(team.length));
          for (final slot in slots.values) {
            expect(slot.team, side);
            expect(slot.x, inInclusiveRange(0, 100));
            expect(slot.y, side == 'A' ? lessThan(50) : greaterThan(50));
          }
          // Primary keeper sits at y=10 (A) or y=90 (B).
          expect(
            slots.values.where((s) => s.y == (side == 'A' ? 10.0 : 90.0)),
            hasLength(1),
          );
        }
      }
    });

    test('draws() + formation() handles 3 and 4 goalkeepers cleanly', () {
      for (final gkCount in [3, 4]) {
        final squad = squadWithKeepers(keepers: gkCount, outfield: 10);
        final splits = draws(squad);
        expect(splits, isNotEmpty);
        for (final split in splits) {
          expect({...split.a, ...split.b}, squad.toSet());
          final keeperDiff =
              (split.a.where((p) => p.keeper).length -
                      split.b.where((p) => p.keeper).length)
                  .abs();
          expect(keeperDiff, lessThanOrEqualTo(1));
          final slots = {
            ...formation(split.a, 'A'),
            ...formation(split.b, 'B'),
          };
          expect(slots, hasLength(squad.length));
          expect(slots.values.toSet(), hasLength(squad.length));
        }
      }
    });
  });

  group('10-point rating scale & Tactics', () {
    testWidgets('TenPointPicker renders 1–10 grid and emits selected score', (
      tester,
    ) async {
      int? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: abonmanTheme(Brightness.dark),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Padding(
                padding: const EdgeInsets.all(16),
                child: TenPointPicker(
                  label: 'Pas',
                  value: selected,
                  onChanged: (value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Pas'), findsOneWidget);
      expect(find.text('–'), findsOneWidget);
      for (int n = 1; n <= 10; n++) {
        expect(
          find.bySemanticsLabel(RegExp('^Pas: $n / 10(?:\\n$n)?\$')),
          findsOneWidget,
        );
      }
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Pas: 9 / 10(\n9)?$')));
      await tester.pumpAndSettle();
      expect(selected, 9);
      expect(find.text('9 / 10'), findsOneWidget);
    });

    testWidgets('TenPointPicker ignores taps when disabled', (tester) async {
      int? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: abonmanTheme(Brightness.light),
          home: Scaffold(
            body: TenPointPicker(
              label: 'Hız',
              value: 7,
              enabled: false,
              onChanged: (value) => selected = value,
            ),
          ),
        ),
      );
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Hız: 10 / 10(\n10)?$')));
      await tester.pumpAndSettle();
      expect(selected, isNull);
    });

    testWidgets('TenPointBar formats Turkish comma readout and empty state', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: abonmanTheme(Brightness.dark),
          home: const Scaffold(
            body: Column(
              children: [
                TenPointBar(label: 'Genel', value: 8.5, decimals: 1),
                TenPointBar(label: 'Yeni', value: null, decimals: 2),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Genel'), findsOneWidget);
      expect(find.text('8,5'), findsOneWidget);
      expect(find.text('Yeni'), findsOneWidget);
      expect(find.text('–'), findsOneWidget);
    });

    test(
      'formationPresets returns expected presets and places preset lines',
      () {
        expect(formationPresets(5), ['Otomatik', '2-1-1', '1-2-1', '2-2']);
        expect(formationPresets(6), ['Otomatik', '2-2-1', '3-1-1', '2-1-2']);
        expect(formationPresets(7), ['Otomatik', '2-3-1', '3-2-1', '2-2-2']);
        expect(formationPresets(8), ['Otomatik', '3-3-1', '3-2-2', '2-3-2']);
        expect(formationPresets(9), ['Otomatik']);

        final seven = List.generate(
          7,
          (i) => Footballer(
            'p$i',
            'm$i',
            'Oyuncu $i',
            i == 0 ? 'KL' : ['DEF', 'DEF', 'ORT', 'ORT', 'ORT', 'FOR'][i - 1],
            7,
            List.filled(skills.length, 7.0),
            dedicated: i == 0,
          ),
        );
        for (final preset in ['2-3-1', '3-2-1', '2-2-2']) {
          final slots = formation(seven, 'A', preset: preset);
          expect(slots, hasLength(7));
          expect(slots['p0']!.y, 10);
          expect(slots.values.toSet(), hasLength(7));
          // Distinct y rows should match the 3 outfield lines + 1 keeper line.
          final distinctRows = slots.values.map((s) => s.y.round()).toSet();
          expect(distinctRows, hasLength(4));
        }
      },
    );

    test('drawsWithConstraints honors sameTeam and differentTeam pairs', () {
      final squad = List.generate(
        10,
        (i) => Footballer(
          'r$i',
          'm$i',
          'Oyuncu $i',
          i < 2 ? 'KL' : ['DEF', 'ORT', 'FOR'][i % 3],
          7.0,
          List.filled(skills.length, 7.0),
          dedicated: i < 2,
        ),
      );

      final together = drawsWithConstraints((
        players: squad,
        constraints: const [(first: 'm2', second: 'm3', together: true)],
      )).first;
      final m2InA = together.a.any((p) => p.member == 'm2');
      final m3InA = together.a.any((p) => p.member == 'm3');
      expect(m2InA, equals(m3InA));

      final apart = drawsWithConstraints((
        players: squad,
        constraints: const [(first: 'm2', second: 'm3', together: false)],
      )).first;
      final apartM2InA = apart.a.any((p) => p.member == 'm2');
      final apartM3InA = apart.a.any((p) => p.member == 'm3');
      expect(apartM2InA, isNot(equals(apartM3InA)));

      final combined = drawsWithConstraints((
        players: squad,
        constraints: const [
          (first: 'm2', second: 'm4', together: true),
          (first: 'm2', second: 'm5', together: false),
        ],
      )).first;
      final cM2 = combined.a.any((p) => p.member == 'm2');
      final cM4 = combined.a.any((p) => p.member == 'm4');
      final cM5 = combined.a.any((p) => p.member == 'm5');
      expect(cM2, equals(cM4));
      expect(cM2, isNot(equals(cM5)));
    });
  });

  group('Turkish search, Smart Paste, Deep Links & ICS Calendar', () {
    test('searchKey folds Turkish İ, I, and diacritics consistently', () {
      expect(searchKey('İlker'), searchKey('ilker'));
      expect(searchKey('İlker'), 'ilker');
      expect(searchKey('IŞIK'), searchKey('isik'));
      expect(searchKey('Şükrü Öztürk Çğ'), 'sukru ozturk cg');
      expect(
        matchesSearch({
          'display_name': 'İlker Özdemir',
          'username': 'ilker',
          'positions': ['ORT'],
        }, 'ilker'),
        isTrue,
      );
      expect(
        matchesSearch({
          'display_name': 'İlker Özdemir',
          'username': 'ilker',
          'positions': ['ORT'],
        }, 'ozdemir'),
        isTrue,
      );
    });

    test(
      'inviteCode extracts 8-char code from full WhatsApp invite messages',
      () {
        final fullMessage = inviteMessage('Kadıköy Çarşamba Tayfa', 'ABNM2026');
        expect(inviteCode(fullMessage), 'ABNM2026');

        const whatsappWithoutLink = '''
Selam arkadaşlar, yeni sezon grubumuz açıldı!
Davet kodun: k9m2p4q8
Uygulamaya girip katılabilirsiniz.
''';
        expect(inviteCode(whatsappWithoutLink), 'K9M2P4Q8');

        const whatsappWithTrailingSlashLink = '''
Abonman’da Salı Akşamı grubuna katıl.
https://abonman.app/davet/a1b2c3d4/
''';
        expect(inviteCode(whatsappWithTrailingSlashLink), 'A1B2C3D4');
      },
    );

    test(
      'parseAppLink normalizes trailing slashes on native and web links',
      () {
        const id = '75a81d20-d975-4df4-9b4b-660c60342388';
        expect(parseAppLink(Uri.parse('abonman://davet/a1b2c3d4/')), (
          route: 'davet',
          token: 'A1B2C3D4',
        ));
        expect(parseAppLink(Uri.parse('abonman://mac/$id/')), (
          route: 'mac',
          token: id,
        ));
        expect(parseAppLink(Uri.parse('${appUrl}davet/a1b2c3d4/?src=wa')), (
          route: 'davet',
          token: 'A1B2C3D4',
        ));
        expect(parseAppLink(Uri.parse('${appUrl}mac/$id/')), (
          route: 'mac',
          token: id,
        ));
        expect(
          parseAppLink(Uri.parse('abonman://davet/a1b2c3d4/extra/')),
          isNull,
        );
      },
    );

    test('buildIcsCalendar emits valid RFC 5545 Europe/Istanbul calendar', () {
      final ics = buildIcsCalendar(
        uid: 'match-42',
        title: 'Çarşamba Maçı, Hafta 1',
        startUtc: DateTime.utc(2026, 12, 19, 18, 0),
        duration: const Duration(hours: 1),
        location: 'Moda Sahil; Saha 2',
        description: 'Erken gelin\nFormalar hazır',
        url: 'https://abonman.app/mac/match-42',
        reminder: const Duration(minutes: 60),
      );
      expect(ics.contains('\r\n'), isTrue);
      expect(ics, contains('BEGIN:VCALENDAR'));
      expect(ics, contains('END:VCALENDAR'));
      expect(ics, contains('TZID:Europe/Istanbul'));
      // 18:00 UTC == 21:00 TRT (+03:00), 1-hour match ends at 22:00 TRT.
      expect(ics, contains('DTSTART;TZID=Europe/Istanbul:20261219T210000'));
      expect(ics, contains('DTEND;TZID=Europe/Istanbul:20261219T220000'));
      expect(ics, contains(r'SUMMARY:Çarşamba Maçı\, Hafta 1'));
      expect(ics, contains(r'LOCATION:Moda Sahil\; Saha 2'));
      expect(ics, contains(r'DESCRIPTION:Erken gelin\nFormalar hazır'));
      expect(ics, contains('URL:https://abonman.app/mac/match-42'));
      expect(ics, contains('BEGIN:VALARM'));
      expect(ics, contains('TRIGGER:-PT60M'));
    });
  });

  test('lib/ contains zero Bekleme Penaltısı minigame references', () {
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue);
    final forbidden = RegExp(
      r'bekleme\s*penalt|penaltı|penalty_game|penaltygame|penaltypage|waitlist_penalty',
      caseSensitive: false,
    );
    final lockerForbidden = RegExp(r'penalt', caseSensitive: false);
    final hits = <String>[];

    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      final content = entity.readAsStringSync();
      if (forbidden.hasMatch(content)) {
        hits.add(normalized);
      }
      if (normalized.contains('/locker/') &&
          lockerForbidden.hasMatch(content)) {
        hits.add('locker:$normalized');
      }
    }
    expect(hits, isEmpty);
  });
}
