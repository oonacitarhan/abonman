import 'package:abonman/core.dart';
import 'package:abonman/game/balance.dart' show skills;
import 'package:intl/intl.dart' show NumberFormat;

const positions = {
  'KL': 'Kaleci',
  'DEF': 'Defans',
  'ORT': 'Orta saha',
  'FOR': 'Forvet',
};
const roles = {'owner': 'Kurucu', 'admin': 'Yönetici', 'member': 'Oyuncu'};
const attributes = skills;

final _tr = NumberFormat('0.##', 'tr_TR');
final _trFixed2 = NumberFormat('0.00', 'tr_TR');
String rating(num? value) => value == null ? '—' : _tr.format(value);
String ratingFixed(num? value) => value == null ? '—' : _trFixed2.format(value);

extension Features on Club {
  bool enabled(String feature) =>
      settings['feature_toggles']?[feature] != false;
}

extension PlayerFields on Json {
  bool get goalkeeper =>
      (this['primary_position'] ?? positionsPlayed.firstOrNull) == 'KL';
  String get name => this['display_name'] ?? 'Oyuncu';
  List<String> get positionsPlayed =>
      (this['positions'] as List?)?.cast<String>() ??
      [this['primary_position'] ?? 'ORT'];
  bool hasPlayer(String id) =>
      this['member_a_id'] == id || this['member_b_id'] == id;
  String get record =>
      "${this['wins']}G  ${this['draws']}B  ${this['losses']}M";
  String get identity => [
    if (this['shirt_number'] != null) '#${this['shirt_number']}',
    positionsPlayed.map((code) => positions[code]).join(' / '),
    if (this['is_guest'] == true)
      'Misafir'
    else if (this['role'] != 'member' && roles[this['role']] != null)
      roles[this['role']],
  ].join('  ·  ');
  String get rosterSubtitle => [
    if (this['shirt_number'] != null) '#${this['shirt_number']}',
    positionsPlayed.map((code) => positions[code]).join(' / '),
  ].join(' · ');
  String? get rolePill => this['is_guest'] == true
      ? 'Misafir'
      : (this['role'] != 'member' ? roles[this['role']] : null);
}

// Search tolerates keyboards without Turkish diacritics.
String searchKey(String text) => text
    .trim()
    .replaceAll('İ', 'i')
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('ç', 'c')
    .replaceAll('ğ', 'g')
    .replaceAll('ö', 'o')
    .replaceAll('ş', 's')
    .replaceAll('ü', 'u');

bool matchesSearch(Json row, String query) {
  final key = searchKey(query);
  if (key.isEmpty) return true;
  if (row['member_a_id'] != null) {
    return searchKey("${row['member_a_name']} ${row['member_b_name']}")
        .contains(key);
  }
  return searchKey(
    "${row.name} @${row['username'] ?? ''} ${row.positionsPlayed.join(' ')} ${row.identity}",
  ).contains(key);
}

const _alphabet = ' abcçdefgğhıijklmnoöpqrsştuüvwxyz';
String _order(String name) => String.fromCharCodes(
  name.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase().runes.map((
    code,
  ) {
    final index = _alphabet.indexOf(String.fromCharCode(code));
    return index < 0 ? code : index;
  }),
);

num valueFor(Json row, String key, {bool assists = true}) {
  if (key == 'contribution' || key == 'rate') {
    final num total = row['goals'] + (assists ? row['assists'] : 0);
    return key == 'contribution'
        ? total
        : row['matches_played'] == 0
        ? 0
        : total / row['matches_played'];
  }
  return row[key] ?? -1;
}

int comparePlayers(Json a, Json b, List<String> fields, {bool assists = true}) {
  for (final key in fields) {
    final diff = valueFor(
      b,
      key,
      assists: assists,
    ).compareTo(valueFor(a, key, assists: assists));
    if (diff != 0) return diff;
  }
  return _order(a.name).compareTo(_order(b.name));
}

Future<List<Json>> fetchCards(String groupId, {String? member}) async {
  final cards = db.rpc('rpc_get_field_cards', params: {'p_group_id': groupId});
  final List rows = await (member == null
      ? cards
      : cards.eq('member_id', member));
  return rows.cast<Json>();
}

Future<List<Json>> fetchRosterForm(
  String groupId, {
  List<String>? members,
}) async {
  final query = db.rpc('rpc_get_roster_form', params: {'p_group_id': groupId});
  if (members != null) {
    return await query
        .inFilter('member_id', members)
        .select('member_id,avg_rating');
  }
  final List rows = await query;
  return [
    for (final row in rows.cast<Json>())
      {
        ...row,
        'wins': (row['recent_form'] as List).where((r) => r == 'G').length,
      },
  ];
}

typedef Standings = ({
  List<Json> seasons,
  String? period,
  List<Json> players,
  List<Json> duos,
  int completed,
});
const activePeriod = 'active';
const allTime = 'all';

Future<Standings> standings(String groupId, String period) async {
  final seasons = await db
      .from('seasons')
      .select('id,name,is_active,start_date')
      .eq('group_id', groupId)
      .order('is_active', ascending: false)
      .order('start_date', ascending: false);
  final season = seasons
      .where(
        (s) =>
            period == activePeriod ? s['is_active'] == true : s['id'] == period,
      )
      .firstOrNull;
  final Json data = await db.rpc(
    'rpc_get_leaderboard',
    params: {'p_group_id': groupId, 'p_season_id': season?['id']},
  );
  return (
    seasons: seasons,
    period: season?['id'] as String?,
    players: (data['players'] as List).cast<Json>(),
    duos: (data['duos'] as List).cast<Json>(),
    completed: data['completed_matches_count'] as int,
  );
}

const historyBatch = 20;
Future<List<Json>> history(
  String groupId,
  String member,
  String? season, {
  int offset = 0,
}) async {
  var query = db
      .from('matches')
      .select('''
    id,kickoff_at,team_a_name,team_b_name,score_a,score_b,
    match_registrations!inner(team),match_goals(scorer_member_id,assist_member_id)
  ''')
      .eq('group_id', groupId)
      .eq('status', 'completed')
      .eq('match_registrations.member_id', member)
      .eq('match_registrations.status', 'main')
      .or(
        'scorer_member_id.eq.$member,assist_member_id.eq.$member',
        referencedTable: 'match_goals',
      );
  if (season != null) query = query.eq('season_id', season);
  return await query
      .order('kickoff_at', ascending: false)
      .order('id')
      .range(offset, offset + historyBatch - 1);
}

Future<Json?> fetchPlayerBadges(String groupId, String memberId) async {
  try {
    final data = await db.rpc(
      'rpc_get_player_badges',
      params: {'p_group_id': groupId, 'p_member_id': memberId},
    );
    return data is Map ? Map<String, dynamic>.from(data) : null;
  } catch (_) {
    return null;
  }
}

Future<Json?> fetchPlayerRivalries(
  String groupId,
  String memberId,
  String? seasonId,
) async {
  try {
    final data = await db.rpc(
      'rpc_get_player_rivalries',
      params: {
        'p_group_id': groupId,
        'p_member_id': memberId,
        'p_season_id': seasonId,
      },
    );
    return data is Map ? Map<String, dynamic>.from(data) : null;
  } catch (_) {
    return null;
  }
}

String? outcome(Json match) {
  final team = (match['match_registrations'] as List).firstOrNull?['team'];
  final a = match['score_a'], b = match['score_b'];
  if (a == null || b == null || team == null) return null;
  if (a == b) return 'B';
  return (team == 'A') == (a > b) ? 'G' : 'M';
}
