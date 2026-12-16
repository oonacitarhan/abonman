import 'package:abonman/core.dart';

import 'data.dart';

enum TableKind {
  results('Genel'),
  scoring('Gol katkısı'),
  voting('Puanlar'),
  pair('İkili uyum'),
  reliability('Katılım');

  const TableKind(this.label);
  final String label;

  Map<String, String> metrics(bool assists) => switch (this) {
    results => {
      'wins': 'Galibiyet',
      'win_rate': 'Galibiyet oranı',
      'matches_played': 'Maç sayısı',
    },
    scoring => {
      if (assists) 'contribution': 'Gol + asist',
      'goals': 'Gol',
      if (assists) 'assists': 'Asist',
      'rate': 'Maç başına',
    },
    voting => {'avg_rating': 'Ortalama puan', 'mvps': 'Maçın oyuncusu'},
    pair => {
      'win_rate': 'Galibiyet oranı',
      'wins': 'Galibiyet',
      'matches_together': 'Birlikte maç',
    },
    reliability => {
      'attendance_rate': 'Katılım oranı',
      'late_cancels': 'Geç iptal',
      'no_shows': 'Gelmedi',
    },
  };
}

List<Json> rankTable(
  Standings data,
  TableKind kind,
  String metric, {
  required String query,
  String? partner,
  bool minimumThree = false,
  bool assists = true,
}) {
  final duos = kind == TableKind.pair;
  final candidates = duos ? data.duos : data.players;
  final fields = [
    metric,
    ...switch (kind) {
      TableKind.results => ['wins', 'win_rate'],
      TableKind.scoring => [if (assists) 'contribution', 'goals'],
      TableKind.voting => ['avg_rating', 'mvps'],
      TableKind.pair => ['win_rate', 'wins', 'matches_together'],
      TableKind.reliability =>
        metric == 'attendance_rate'
            ? ['matches_played']
            : ['late_cancels', 'no_shows'],
    },
  ];
  return candidates.where((row) {
    if (!matchesSearch(row, query)) return false;
    if (duos) return partner == null || row.hasPlayer(partner);
    if (kind == TableKind.reliability) return row['attendance_rate'] != null;
    if (minimumThree && data.completed >= 3 && row['matches_played'] < 3) {
      return false;
    }
    if (kind == TableKind.voting) {
      return !row.goalkeeper && (row['avg_rating'] != null || row['mvps'] > 0);
    }
    if (kind == TableKind.scoring) {
      return row['goals'] > 0 ||
          (assists && row['assists'] > 0) ||
          row['matches_played'] > 0;
    }
    return row['matches_played'] > 0;
  }).toList()..sort((a, b) => comparePlayers(a, b, fields, assists: assists));
}
