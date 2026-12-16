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
    this.canKeep = false,
    this.dedicated = false,
  });

  final String id, member, name, position;
  final int? number;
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
        ((card[key] as num?) ?? 0).clamp(0, 5).toDouble();
    final dedicated = row['slot_type'] == 'gk';
    final keeper = dedicated || card['primary_position'] == 'KL';
    return Footballer(
      row['id'],
      row['member_id'],
      name,
      dedicated ? 'KL' : card['primary_position'] ?? 'ORT',
      keeper ? 0 : score('overall'),
      keeper ? const [] : skills.keys.map(score).toList(),
      recentAverage: keeper ? null : (card['avg_rating'] as num?)?.toDouble(),
      number: card['shirt_number'],
      canKeep: card['positions']?.contains('KL') ?? false,
      dedicated: dedicated,
    );
  }
}

class _Stats {
  _Stats(List<Footballer> players) {
    double best = 0, second = 0;
    int field = 0;
    for (final p in players) {
      positions[p.position] = (positions[p.position] ?? 0) + 1;
      if (p.keeper) continue;
      field++;
      total += p.overall;
      form += p.recentAverage ?? p.overall;
      if (p.overall >= best) {
        second = best;
        best = p.overall;
      } else {
        second = max(second, p.overall);
      }
      for (int i = 0; i < stars.length; i++) {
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
  final cost =
      84 * average +
      28 * top +
      18 * keepers +
      6 * excess +
      .7 * positions +
      25 * delta +
      25 * size;
  final penalty =
      76 * average +
      18 * top +
      10 * keepers +
      3.5 * excess +
      22 * delta +
      15 * size;
  return (cost: cost, fairness: (100 - penalty).round().clamp(0, 100));
}

typedef Split = ({List<Footballer> a, List<Footballer> b});

// Run off the UI isolate. All legal splits are considered through 8v8.
// For larger sides a fixed budget of local swaps bounds work on older devices.
List<Split> draws(List<Footballer> players) {
  if (players.length < 2) return [];
  final group = [...players]..sort((a, b) => a.id.compareTo(b.id));
  final n = group.length, size = (n + 1) ~/ 2;
  final keepers = group.where((p) => p.keeper).toList();
  final keeperTarget = (keepers.length + 1) ~/ 2;
  final index = {for (final (i, p) in group.indexed) p.id: i};
  final ranked = <int, double>{};
  void add(List<Footballer> a, List<Footballer> b) {
    int mask = 0;
    for (final p in a) {
      mask |= 1 << index[p.id]!;
    }
    // Swapping shirt colours alone is not a new draw.
    final key = mask.isOdd ? mask : (1 << n) - 1 - mask;
    ranked.putIfAbsent(key, () => evaluate(a, b).cost);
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

      var score = evaluate(a, b).cost;
      for (int round = 0; round < 12; round++) {
        int x = -1, y = -1;
        for (int i = 0; i < a.length; i++) {
          for (int j = 0; j < b.length; j++) {
            if (a[i].keeper != b[j].keeper) continue;
            swap(i, j);
            final next = evaluate(a, b).cost;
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

Map<String, Slot> formation(List<Footballer> team, String side) {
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
    return rank == 0 ? b.stars.last.compareTo(a.stars.last) : rank;
  });
  final keeper = candidates.firstOrNull;
  if (keeper != null) place(keeper, 50, 8);
  final field = team.where((p) => p != keeper).toList();
  final lines = <List<Footballer>>[];
  final defence = field.where((p) => p.keeper || p.position == 'DEF').toList();
  final attack = field.where((p) => p.position == 'FOR').toList();
  final middle =
      field.where((p) => !defence.contains(p) && !attack.contains(p)).toList()
        ..sort(
          (a, b) =>
              (b.stars[3] - b.stars[1]).compareTo(a.stars[3] - a.stars[1]),
        );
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
  final start = keeper == null ? 12.0 : 18.0;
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
