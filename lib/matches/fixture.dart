import 'package:abonman/core.dart';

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
  Uri? get location {
    final uri = Uri.tryParse(row['venues']?['maps_url'] ?? '');
    if (uri == null ||
        !uri.hasAuthority ||
        !['https', 'http'].contains(uri.scheme)) {
      return null;
    }
    return uri;
  }

  String shareMessage({required bool includeRoster}) {
    Iterable<String> players(List<Json> regs) => regs.indexed.map((entry) {
      final member = entry.$2['group_members'] as Json;
      final gk = entry.$2['slot_type'] == 'gk';
      return "${entry.$1 + 1}. ${playerName(member)}${gk ? ' · Kaleci' : ''}${member['is_guest'] == true ? ' (Misafir)' : ''}";
    });
    return [
      '*$title* ($format)',
      '$date · $time',
      ?venue,
      if (location != null) location.toString(),
      if (status == 'cancelled') 'Maç iptal edildi.',
      if (status == 'completed')
        "${row['team_a_name']} ${row['score_a']} – ${row['score_b']} ${row['team_b_name']}",
      if (status == 'scheduled' && opens.isAfter(DateTime.now()))
        "Kayıt açılışı · ${formatTime(opens, 'd MMMM HH:mm')}",
      '',
      '*Asil kadro (${main.length}/$capacity)*',
      if (includeRoster) ...players(main),
      if (waiting.isNotEmpty) ...[
        '*Yedekler (${waiting.length})*',
        if (includeRoster) ...players(waiting),
      ],
      '',
      '${appUrl}mac/$id',
    ].join('\n');
  }
}

String formatTime(DateTime instant, String pattern) =>
    DateFormat(pattern, 'tr_TR').format(turkeyTime(instant));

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
