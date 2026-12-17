import 'package:abonman/core.dart';

/// Share template modes for WhatsApp / system share.
enum ShareTemplate { invite, roster, summary }

/// Snapshot of a match. Only the database may allocate places or promote a
/// substitute. All calculations here are previews for labels and warnings.
class Fixture {
  Fixture(this.row)
    : roster = List<Json>.of(
        ((row['match_registrations'] as List?) ?? []).cast<Json>(),
      )..sort((a, b) => (a['queue_order'] as int).compareTo(b['queue_order']));

  final Json row;
  final List<Json> roster;
  List<Json> withStatus(String value) =>
      roster.where((r) => r['status'] == value).toList();
  late final main = withStatus('main');
  late final waiting = withStatus('waitlist');
  late final DateTime kickoff = DateTime.parse(row['kickoff_at']).toUtc();
  late final DateTime opens = DateTime.parse(row['signup_opens_at']).toUtc();
  String get status => row['status'];
  String get id => row['id'];
  String get title => row['title'];
  String get format => "${row['players_per_side']}v${row['players_per_side']}";
  int get capacity => (row['players_per_side'] as int) * 2;
  bool get terminal => status == 'completed' || status == 'cancelled';
  bool get hasQuota => row['gk_quota_enabled'] == true;
  int get keepers => main.where((r) => r['slot_type'] == 'gk').length;
  int get quota => hasQuota ? row['gk_quota_count'] : 0;
  int get outfieldCount => main.length - keepers;
  int get outfieldCapacity => hasQuota ? capacity - quota : capacity;
  bool get hasTeams => main.any((r) => r['team'] == 'A' || r['team'] == 'B');
  bool slotFull(bool goalkeeper) =>
      main.length >= capacity ||
      (hasQuota &&
          (goalkeeper
              ? keepers >= quota
              : main.length - keepers >= capacity - quota));

  Json? registration(String memberId) =>
      roster.where((r) => r['member_id'] == memberId).firstOrNull;

  /// Computed by PostgreSQL (public.waitlist_position).
  int? position(String memberId) =>
      registration(memberId)?['waitlist_position'] as int?;

  bool late(DateTime now, num hours) {
    final remaining = kickoff.difference(now);
    return remaining > Duration.zero &&
        remaining < Duration(seconds: (hours * 3600).round());
  }

  String stateAt(DateTime now) {
    if (terminal || status == 'locked' || status == 'teams_ready') {
      return status;
    }
    if (!kickoff.isAfter(now)) return 'started';
    return opens.isAfter(now) ? 'scheduled' : 'open';
  }

  String get date => formatTime(kickoff, 'd MMMM EEEE');
  String get time => formatTime(kickoff, 'HH:mm');
  String? get venue => row['venues']?['name'];
  double? get venueLat => (row['venues']?['latitude'] as num?)?.toDouble();
  double? get venueLng => (row['venues']?['longitude'] as num?)?.toDouble();
  String? get venueNotes {
    final raw = (row['venues']?['notes'] as String?)?.trim();
    return raw == null || raw.isEmpty ? null : raw;
  }

  Uri? get location {
    final uri = Uri.tryParse(row['venues']?['maps_url'] ?? '');
    if (uri == null ||
        !uri.hasAuthority ||
        !['https', 'http'].contains(uri.scheme)) {
      return null;
    }
    return uri;
  }

  String get scoreLine =>
      "${row['team_a_name'] ?? 'A'} ${row['score_a'] ?? '–'} – ${row['score_b'] ?? '–'} ${row['team_b_name'] ?? 'B'}";

  ShareTemplate get defaultShareTemplate {
    if (status == 'completed') return ShareTemplate.summary;
    if (status == 'teams_ready' || hasTeams) return ShareTemplate.roster;
    return ShareTemplate.invite;
  }

  String shareMessage({
    required bool includeRoster,
    ShareTemplate? template,
    List<Json>? goals,
    String? mvpName,
  }) {
    final mode =
        template ??
        (includeRoster ? ShareTemplate.roster : ShareTemplate.invite);
    Iterable<String> formatPlayers(List<Json> regs) => regs.indexed.map((
      entry,
    ) {
      final member = entry.$2['group_members'] as Json;
      final gk = entry.$2['slot_type'] == 'gk';
      return "${entry.$1 + 1}. ${playerName(member)}${gk ? ' · Kaleci' : ''}${member['is_guest'] == true ? ' (Misafir)' : ''}";
    });

    if (mode == ShareTemplate.summary) {
      final namesByMember = <String, String>{
        for (final r in roster)
          if (r['member_id'] is String && r['group_members'] is Json)
            r['member_id'] as String: playerName(r['group_members'] as Json),
      };
      final scorerCounts = <String, int>{};
      final assistCounts = <String, int>{};
      for (final g in goals ?? const <Json>[]) {
        final scorer = g['scorer_member_id'] as String?;
        if (scorer != null) {
          final label = namesByMember[scorer];
          if (label != null) {
            scorerCounts[label] = (scorerCounts[label] ?? 0) + 1;
          }
        }
        final assist = g['assist_member_id'] as String?;
        if (assist != null) {
          final label = namesByMember[assist];
          if (label != null) {
            assistCounts[label] = (assistCounts[label] ?? 0) + 1;
          }
        }
      }
      String formatTally(Map<String, int> map) {
        final entries = map.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        return entries
            .map((e) => e.value > 1 ? '${e.key} (${e.value})' : e.key)
            .join(', ');
      }

      final resolvedMvp =
          mvpName ??
          (row['mvp'] is Json ? playerName(row['mvp'] as Json) : null) ??
          (row['mvp_member_id'] is String
              ? namesByMember[row['mvp_member_id']]
              : null);
      final votingOpen =
          status == 'completed' && row['voting_revealed_at'] == null;

      return [
        '*$title* ($format)',
        '$date · $time',
        ?venue,
        '',
        if (status == 'cancelled') 'Maç iptal edildi.' else '*$scoreLine*',
        if (scorerCounts.isNotEmpty) 'Goller: ${formatTally(scorerCounts)}',
        if (assistCounts.isNotEmpty) 'Asistler: ${formatTally(assistCounts)}',
        if (resolvedMvp != null) 'Maçın oyuncusu: $resolvedMvp',
        if (votingOpen) 'Oylamaya katıl:',
        '',
        '${appUrl}mac/$id',
      ].join('\n');
    }

    if (mode == ShareTemplate.invite) {
      final openTotal = (capacity - main.length).clamp(0, capacity);
      final openGk = hasQuota ? (quota - keepers).clamp(0, quota) : 0;
      final openOutfield = hasQuota
          ? (outfieldCapacity - outfieldCount).clamp(0, outfieldCapacity)
          : openTotal;
      String? callout;
      if (status == 'cancelled') {
        callout = 'Maç iptal edildi.';
      } else if (status == 'completed') {
        callout = scoreLine;
      } else if (status == 'scheduled' && opens.isAfter(DateTime.now())) {
        callout = "Kayıt açılışı · ${formatTime(opens, 'd MMMM HH:mm')}";
      } else if (openTotal > 0) {
        if (hasQuota && openGk > 0 && openOutfield > 0) {
          callout =
              'Son $openTotal yer! ($openOutfield saha, $openGk kaleci lazım)';
        } else if (hasQuota && openGk > 0) {
          callout = 'Son $openGk yer! $openGk kaleci lazım';
        } else {
          callout = 'Son $openTotal yer!';
        }
      } else {
        callout = waiting.isEmpty
            ? 'Kadro doldu.'
            : 'Kadro doldu · ${waiting.length} yedek';
      }

      return [
        '*$title* ($format)',
        '$date · $time',
        ?venue,
        ?venueNotes,
        callout,
        '',
        '*Asil kadro (${main.length}/$capacity)*',
        if (includeRoster) ...formatPlayers(main),
        if (waiting.isNotEmpty) ...[
          '*Yedekler (${waiting.length})*',
          if (includeRoster) ...formatPlayers(waiting),
        ],
        '',
        '${appUrl}mac/$id',
        if (location != null) 'Konum: $location',
      ].join('\n');
    }

    // ShareTemplate.roster
    final teamA = main.where((r) => r['team'] == 'A').toList();
    final teamB = main.where((r) => r['team'] == 'B').toList();
    final unassigned = main
        .where((r) => r['team'] != 'A' && r['team'] != 'B')
        .toList();

    return [
      '*$title* ($format)',
      '$date · $time',
      ?venue,
      ?venueNotes,
      if (status == 'cancelled') 'Maç iptal edildi.',
      if (status == 'completed') scoreLine,
      if (status == 'scheduled' && opens.isAfter(DateTime.now()))
        "Kayıt açılışı · ${formatTime(opens, 'd MMMM HH:mm')}",
      '',
      if (hasTeams) ...[
        '*${row['team_a_name'] ?? 'A'} (${teamA.length})*',
        if (includeRoster) ...formatPlayers(teamA),
        '',
        '*${row['team_b_name'] ?? 'B'} (${teamB.length})*',
        if (includeRoster) ...formatPlayers(teamB),
        if (unassigned.isNotEmpty) ...[
          '',
          '*Takımsız (${unassigned.length})*',
          if (includeRoster) ...formatPlayers(unassigned),
        ],
      ] else ...[
        '*Asil kadro (${main.length}/$capacity)*',
        if (includeRoster) ...formatPlayers(main),
      ],
      if (waiting.isNotEmpty) ...[
        '*Yedekler (${waiting.length})*',
        if (includeRoster) ...formatPlayers(waiting),
      ],
      '',
      '${appUrl}mac/$id',
      if (location != null) 'Konum: $location',
    ].join('\n');
  }
}

String formatTime(DateTime instant, String pattern) =>
    DateFormat(pattern, 'tr_TR').format(turkeyTime(instant));

/// Turkish accusative suffix for a repeat-week button label, e.g. "24 Nis Perşembe'yi aç".
String repeatDateButtonLabel(DateTime kickoff) {
  final datePart = formatTime(kickoff, 'd MMM');
  final day = formatTime(kickoff, 'EEEE');
  final suffix = switch (day) {
    'Salı' || 'Çarşamba' || 'Cuma' => '’yı',
    'Pazar' => '’ı',
    _ => '’yi',
  };
  return '$datePart $day$suffix aç';
}

/// Rows follow the priority of abonman_private.season_for (active, latest start, id).
String? seasonAtKickoff(List<Json> seasons, DateTime kickoff) {
  final day = formatTime(kickoff, 'yyyy-MM-dd');
  for (final season in seasons) {
    final end = season['end_date'] as String?;
    if (day.compareTo(season['start_date']) >= 0 &&
        (end == null || day.compareTo(end) <= 0)) {
      return season['name'] as String;
    }
  }
  return null;
}

String repeatTitle(String title) => title.replaceFirstMapped(
  RegExp(r'(#)(\d+)$|(\d+)(\.\s*hafta)$', caseSensitive: false),
  (m) => m[2] != null
      ? '#${int.parse(m[2]!) + 1}'
      : '${int.parse(m[3]!) + 1}${m[4]}',
);

/// Inputs are wall-clock values in Turkey regardless of the device timezone.
DateTime kickoffInstant(DateTime date, TimeOfDay time) =>
    DateTime.utc(date.year, date.month, date.day, time.hour - 3, time.minute);

DateTime nextKickoff(DateTime now, int weekday, String hhmm) {
  final day = turkeyTime(now);
  final parts = hhmm.split(':');
  final initial = kickoffInstant(
    DateTime.utc(day.year, day.month, day.day + (weekday - day.weekday) % 7),
    TimeOfDay(hour: int.parse(parts.first), minute: int.parse(parts.last)),
  );
  return initial.isAfter(now.add(const Duration(hours: 1)))
      ? initial
      : initial.add(const Duration(days: 7));
}
