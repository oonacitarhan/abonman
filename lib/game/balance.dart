import 'dart:math';

const skills = {
  'pace': 'Hız',
  'shooting': 'Şut',
  'passing': 'Pas',
  'defending': 'Defans',
  'physical': 'Fizik',
};

class Footballer {
  Footballer(
    this.id,
    this.member,
    this.name,
    this.position,
    this.overall,
    this.stars, {
    this.recentAverage,
    this.number,
    this.avatarUrl,
    this.canKeep = false,
    this.dedicated = false,
  });

  final String id, member, name, position;
  final int? number;
  final String? avatarUrl;
  final double overall;
  final double? recentAverage;
  final List<double> stars;
  final bool canKeep, dedicated;
  bool get keeper => position == 'KL';

  factory Footballer.fromCard(
    Map<String, dynamic> row,
    Map<String, dynamic> card,
    String name,
  ) {
    double score(String key) =>
        ((card[key] as num?) ?? 0).clamp(0, 10).toDouble();
    final dedicated = row['slot_type'] == 'gk';
    final keeper = dedicated || card['primary_position'] == 'KL';
    final profile = row['group_members']?['profiles'];
    return Footballer(
      row['id'],
      row['member_id'],
      name,
      dedicated ? 'KL' : card['primary_position'] ?? 'ORT',
      keeper ? 0 : score('overall'),
      keeper ? const [] : skills.keys.map(score).toList(),
      recentAverage: keeper
          ? null
          : (card['avg_rating'] as num?)?.clamp(0, 10).toDouble(),
      number: profile?['shirt_number'] ?? card['shirt_number'],
      avatarUrl: profile?['avatar_url'] ?? card['avatar_url'],
      canKeep: card['positions']?.contains('KL') ?? false,
      dedicated: dedicated,
    );
  }
}

typedef TeamSummary = ({
  int count,
  int fieldCount,
  int ratedCount,
  double avgOverall,
  double avgForm,
  List<double> skillAverages,
});

TeamSummary teamSummary(List<Footballer> players) {
  final stats = _Stats(players);
  return (
    count: players.length,
    fieldCount: stats.field,
    ratedCount: stats.rated,
    avgOverall: stats.average,
    avgForm: stats.form,
    skillAverages: List<double>.unmodifiable(stats.stars),
  );
}

class _Stats {
  _Stats(List<Footballer> players) {
    double best = 0, second = 0;
    for (final p in players) {
      positions[p.position] = (positions[p.position] ?? 0) + 1;
      if (p.keeper) continue;
      field++;
      if (p.overall > 0) rated++;
      total += p.overall;
      form += p.recentAverage ?? p.overall;
      if (p.overall >= best) {
        second = best;
        best = p.overall;
      } else {
        second = max(second, p.overall);
      }
      final limit = min(stars.length, p.stars.length);
      for (int i = 0; i < limit; i++) {
        stars[i] += p.stars[i];
      }
    }
    if (field == 0) return;
    average = total / field;
    form /= field;
    top = field == 1 ? best : (best + second) / 2;
    for (int i = 0; i < stars.length; i++) {
      stars[i] = (stars[i] * 10 / field).round() / 10;
    }
  }
  int field = 0, rated = 0;
  double total = 0, average = 0, form = 0, top = 0;
  final stars = List<double>.filled(skills.length, 0);
  final positions = <String, int>{};
}

typedef Balance = ({double cost, int fairness});

// Compare the two gaps separately. A skill advantage on one side must not
// cancel out a form advantage on the other.
const formPercent = 40;

Balance evaluate(List<Footballer> a, List<Footballer> b) {
  if (a.isEmpty || b.isEmpty) return (cost: 9999.0, fairness: 0);
  final left = _Stats(a), right = _Stats(b);
  final skillGap = (left.average - right.average).abs();
  final formGap = (left.form - right.form).abs();
  final average = skillGap + formPercent / 100 * (formGap - skillGap);
  final top = (left.top - right.top).abs();
  int positions = 0, excess = 0, keepers = 0;
  for (final pos in const ['KL', 'DEF', 'ORT', 'FOR']) {
    final diff = ((left.positions[pos] ?? 0) - (right.positions[pos] ?? 0))
        .abs();
    positions += diff;
    excess += diff - diff % 2;
    if (pos == 'KL') keepers = diff - diff % 2;
  }
  double delta = 0;
  for (int i = 0; i < skills.length; i++) {
    delta += (left.stars[i] - right.stars[i]).abs() / skills.length;
  }
  final size = max(0, (a.length - b.length).abs() - 1);
  // Weights are calibrated for the native 0–10 point rating scale.
  final cost =
      42 * average +
      14 * top +
      18 * keepers +
      6 * excess +
      .7 * positions +
      12.5 * delta +
      25 * size;
  final penalty =
      38 * average +
      9 * top +
      10 * keepers +
      3.5 * excess +
      11 * delta +
      15 * size;
  return (cost: cost, fairness: (100 - penalty).round().clamp(0, 100));
}

typedef Split = ({List<Footballer> a, List<Footballer> b});
typedef DrawConstraint = ({String first, String second, bool together});
typedef DrawRequest = ({
  List<Footballer> players,
  List<DrawConstraint> constraints,
});

List<String> formationPresets(int playersPerSide) => switch (playersPerSide) {
  5 => const ['Otomatik', '2-1-1', '1-2-1', '2-2'],
  6 => const ['Otomatik', '2-2-1', '3-1-1', '2-1-2'],
  7 => const ['Otomatik', '2-3-1', '3-2-1', '2-2-2'],
  8 => const ['Otomatik', '3-3-1', '3-2-2', '2-3-2'],
  _ => const ['Otomatik'],
};

List<Split> drawsWithConstraints(DrawRequest request) =>
    draws(request.players, constraints: request.constraints);

// Run off the UI isolate. All legal splits are considered through 8v8.
// For larger sides a fixed budget of local swaps bounds work on older devices.
List<Split> draws(
  List<Footballer> players, {
  List<DrawConstraint> constraints = const [],
}) {
  if (players.length < 2) return [];
  final group = [...players]..sort((a, b) => a.id.compareTo(b.id));
  final n = group.length, size = (n + 1) ~/ 2;
  final keepers = group.where((p) => p.keeper).toList();
  final keeperTarget = (keepers.length + 1) ~/ 2;
  final index = {for (final (i, p) in group.indexed) p.id: i};
  final byMember = {for (final (i, p) in group.indexed) p.member: i};
  final pairs = <(int, int, bool)>[];
  for (final c in constraints) {
    final i = byMember[c.first] ?? index[c.first];
    final j = byMember[c.second] ?? index[c.second];
    if (i != null && j != null && i != j) {
      pairs.add((i, j, c.together));
    }
  }
  int violations(int mask) {
    int count = 0;
    for (final (i, j, together) in pairs) {
      final same = ((mask >> i).isOdd) == ((mask >> j).isOdd);
      if (same != together) count++;
    }
    return count;
  }

  int maskFor(List<Footballer> a) {
    int mask = 0;
    for (final p in a) {
      mask |= 1 << index[p.id]!;
    }
    return mask;
  }

  final ranked = <int, double>{};
  void add(List<Footballer> a, List<Footballer> b) {
    final mask = maskFor(a);
    // Swapping shirt colours alone is not a new draw.
    final key = mask.isOdd ? mask : (1 << n) - 1 - mask;
    ranked.putIfAbsent(
      key,
      () => evaluate(a, b).cost + violations(key) * 500.0,
    );
  }

  if (n <= 16) {
    final a = <Footballer>[], b = <Footballer>[];
    void search(int i, int keepersLeft) {
      if (keepersLeft < 0 || keepersLeft > size - a.length) return;
      if (i == n) {
        add(a, b);
        return;
      }
      final p = group[i];
      if (a.length < size) {
        a.add(p);
        search(i + 1, keepersLeft - (p.keeper ? 1 : 0));
        a.removeLast();
      }
      if (b.length < n - size) {
        b.add(p);
        search(i + 1, keepersLeft);
        b.removeLast();
      }
    }

    search(0, keeperTarget);
  } else {
    final rng = Random(21);
    final field = group.where((p) => !p.keeper).toList();
    final outTarget = size - keeperTarget;
    for (int trial = 0; trial < 32; trial++) {
      keepers.shuffle(rng);
      field.shuffle(rng);
      final a = [...keepers.take(keeperTarget), ...field.take(outTarget)];
      final b = [...keepers.skip(keeperTarget), ...field.skip(outTarget)];
      void swap(int i, int j) {
        final p = a[i];
        a[i] = b[j];
        b[j] = p;
      }

      double totalCost() =>
          evaluate(a, b).cost + violations(maskFor(a)) * 500.0;

      var score = totalCost();
      for (int round = 0; round < 12; round++) {
        int x = -1, y = -1;
        for (int i = 0; i < a.length; i++) {
          for (int j = 0; j < b.length; j++) {
            if (a[i].keeper != b[j].keeper) continue;
            swap(i, j);
            final next = totalCost();
            swap(i, j);
            if (next < score - .001) {
              score = next;
              x = i;
              y = j;
            }
          }
        }
        if (x < 0) break;
        swap(x, y);
      }
      add(a, b);
    }
  }
  final candidates = ranked.keys.toList()
    ..sort((a, b) {
      final order = ranked[a]!.compareTo(ranked[b]!);
      return order == 0 ? a.compareTo(b) : order;
    });
  final chosen = <int>[];
  for (final distance in [if (n >= 10) 4, 2]) {
    for (final mask in candidates) {
      if (chosen.length >= 8) break;
      if (chosen.every((previous) {
        int count = 0;
        for (int bits = mask ^ previous; bits != 0; bits &= bits - 1) {
          count++;
        }
        return min(count, n - count) >= distance;
      })) {
        chosen.add(mask);
      }
    }
    if (chosen.length >= 4) break;
  }
  return chosen.map((mask) {
    final a = <Footballer>[], b = <Footballer>[];
    for (final (i, p) in group.indexed) {
      ((mask >> i).isOdd ? a : b).add(p);
    }
    return (a: a, b: b);
  }).toList();
}

typedef Slot = ({String team, double x, double y});

Map<String, Slot> formation(
  List<Footballer> team,
  String side, {
  String? preset,
}) {
  if (team.isEmpty) return {};
  final result = <String, Slot>{};
  void place(Footballer p, double x, double y) {
    result[p.id] = (team: side, x: x, y: side == 'A' ? y : 100 - y);
  }

  final candidates = team.where((p) => p.keeper || p.canKeep).toList();
  int priority(Footballer p) => p.dedicated
      ? 2
      : p.keeper
      ? 1
      : 0;
  candidates.sort((a, b) {
    final rank = priority(b).compareTo(priority(a));
    if (rank != 0) return rank;
    final overall = b.overall.compareTo(a.overall);
    if (overall != 0) return overall;
    final form = (b.recentAverage ?? b.overall).compareTo(
      a.recentAverage ?? a.overall,
    );
    return form != 0 ? form : a.id.compareTo(b.id);
  });
  final keeper = candidates.firstOrNull;
  if (keeper != null) place(keeper, 50, 10);
  final field = team.where((p) => p != keeper).toList();
  double midBias(Footballer p) =>
      p.stars.length >= 4 ? p.stars[3] - p.stars[1] : 0;
  final lines = <List<Footballer>>[];

  final presetCounts = preset == null || preset == 'Otomatik'
      ? null
      : preset
            .split('-')
            .map(int.tryParse)
            .whereType<int>()
            .where((n) => n > 0)
            .toList();

  if (presetCounts != null && presetCounts.isNotEmpty && field.isNotEmpty) {
    int posRank(Footballer p) => switch (p.position) {
      'KL' => 0,
      'DEF' => 1,
      'ORT' => 2,
      'FOR' => 3,
      _ => 2,
    };
    final ordered = [...field]
      ..sort((a, b) {
        final pos = posRank(a).compareTo(posRank(b));
        if (pos != 0) return pos;
        final bias = midBias(b).compareTo(midBias(a));
        return bias != 0 ? bias : a.id.compareTo(b.id);
      });
    int cursor = 0;
    for (int i = 0; i < presetCounts.length && cursor < ordered.length; i++) {
      final isLast = i == presetCounts.length - 1;
      final end = isLast
          ? ordered.length
          : min(ordered.length, cursor + presetCounts[i]);
      lines.add(ordered.sublist(cursor, end));
      cursor = end;
    }
  } else {
    final defence = field
        .where((p) => p.keeper || p.position == 'DEF')
        .toList();
    final attack = field.where((p) => p.position == 'FOR').toList();
    final middle =
        field.where((p) => !defence.contains(p) && !attack.contains(p)).toList()
          ..sort((a, b) => midBias(b).compareTo(midBias(a)));
    if (middle.length >= 4) {
      final count = middle.length;
      if (defence.isEmpty) {
        final take = (count * .35).round();
        defence.addAll(middle.take(take));
        middle.removeRange(0, take);
      }
      if (attack.isEmpty) {
        final start = middle.length - (count * .25).round();
        attack.addAll(middle.skip(start));
        middle.removeRange(start, middle.length);
      }
    }
    for (final line in [defence, middle, attack]) {
      final rows = (line.length / 4).ceil();
      int cursor = 0;
      for (int i = 0; i < rows; i++) {
        final end = cursor + ((line.length - cursor) / (rows - i)).ceil();
        lines.add(line.sublist(cursor, end));
        cursor = end;
      }
    }
  }
  final start = keeper == null ? 12.0 : 20.0;
  for (final (i, line) in lines.indexed) {
    final y = lines.length == 1
        ? 30.0
        : start + i * (43 - start) / (lines.length - 1);
    for (final (j, p) in line.indexed) {
      place(
        p,
        50 + (j - (line.length - 1) / 2) * min(38, 100 / line.length),
        y,
      );
    }
  }
  return result;
}
