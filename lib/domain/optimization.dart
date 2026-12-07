import 'dart:math';
import 'models.dart';
import 'simulation.dart';

enum Objective {
  raid('Progression du raid'),
  damage('Dégâts utiles'),
  kills('Ennemis éliminés'),
  waves('Vagues terminées'),
  win('Taux de victoire'),
  stable('Régularité'),
  custom('Score personnalisé');

  const Objective(this.label);
  final String label;
  double score(Result r, Raid raid, List<double> weights) => switch (this) {
    Objective.raid => r.samples > 0 && raid.waves > 1 ? r.waves : r.kills,
    Objective.damage => r.total.damage,
    Objective.kills => r.kills,
    Objective.waves => r.samples > 0 ? r.waves : r.win,
    Objective.win => r.win,
    Objective.stable =>
      r.total.damage == 0 ? 0 : 1 / (1 + r.deviation / r.total.damage),
    Objective.custom =>
      weights[0] * r.total.damage / 1000 +
          weights[1] * r.kills +
          weights[2] * r.waves +
          weights[3] * r.win -
          weights[4] * r.deviation / 1000,
  };
}

class SearchRequest {
  const SearchRequest(
    this.pool,
    this.raid,
    this.averages,
    this.synergies, {
    this.required = const {},
    this.locked = const {},
    this.world = '',
    this.minimum = 0,
    this.objective = Objective.raid,
    this.weights = const [1, 1, 1, 1, 1],
    this.hybrid = true,
    this.limit = 10,
    this.budget = 3500,
    this.samples = 300,
    this.originalOrder = const [],
  });
  final List<Fighter> pool;
  final Raid raid;
  final Averages averages;
  final List<Synergy> synergies;
  final Set<String> required;
  final Map<int, String> locked;
  final String world;
  final int minimum, limit, budget, samples;
  final Objective objective;
  final List<double> weights;
  final List<String> originalOrder;
  SearchRequest withFixedOrder(List<String> members) => SearchRequest(
    pool,
    raid,
    averages,
    synergies,
    required: required,
    locked: locked,
    world: world,
    minimum: minimum,
    objective: objective,
    weights: weights,
    hybrid: hybrid,
    limit: limit,
    budget: budget,
    samples: samples,
    originalOrder: members,
  );
  bool allowedAt(String id, int position) =>
      !originalOrder.contains(id) || originalOrder[position] == id;
  final bool hybrid;
}

class Candidate {
  const Candidate(this.team, this.result, this.score);
  final List<Fighter> team;
  final Result result;
  final double score;
}

sealed class SearchUpdate {
  const SearchUpdate();
}

class SearchResult extends SearchUpdate {
  const SearchResult(
    this.ranking,
    this.exhaustive,
    this.evaluated,
    this.hybrid,
  );
  final List<Candidate> ranking;
  final bool exhaustive, hybrid;
  final int evaluated;
  bool get global => exhaustive && !hybrid;
}

class SearchProgress extends SearchUpdate {
  const SearchProgress(this.stage, this.fraction);
  final String stage;
  final double fraction;
}

class TeamOptimizationEngine {
  const TeamOptimizationEngine();

  Iterable<List<Fighter>> lineups(SearchRequest input) sync* {
    final options = {for (final fighter in input.pool) fighter.id: fighter};
    final mandatory = {...input.required, ...input.locked.values};
    if (mandatory.length > 5 ||
        !mandatory.every(options.containsKey) ||
        input.locked.values.toSet().length != input.locked.length) {
      return;
    }
    final used = <String>{};
    final lineup = <Fighter>[];
    Iterable<List<Fighter>> expand(int slot, int worldCount) sync* {
      if (5 - slot + worldCount < input.minimum ||
          mandatory.difference(used).length > 5 - slot) {
        return;
      }
      if (slot == 5) {
        yield List.of(lineup);
        return;
      }
      final locked = input.locked[slot];
      final candidates = locked == null ? input.pool : [options[locked]!];
      for (final f in candidates) {
        if (!input.allowedAt(f.id, slot) ||
            used.contains(f.id) ||
            (locked == null && input.locked.containsValue(f.id))) {
          continue;
        }
        used.add(f.id);
        lineup.add(f);
        yield* expand(
          slot + 1,
          worldCount +
              (f.world.toLowerCase() == input.world.toLowerCase() ? 1 : 0),
        );
        lineup.removeLast();
        used.remove(f.id);
      }
    }

    yield* expand(0, 0);
  }

  SearchResult run(
    SearchRequest input,
    void Function(SearchProgress) progress,
  ) {
    for (final event in steps(input)) {
      switch (event) {
        case SearchProgress():
          progress(event);
        case SearchResult():
          return event;
      }
    }
    throw StateError('La recherche n’a produit aucun résultat.');
  }

  Iterable<SearchUpdate> steps(SearchRequest input) sync* {
    final raid = input.raid.against(input.pool);
    final random = Random(raid.seed);
    final best = <Candidate>[];
    final seen = <String>{};
    var count = 0;
    void register(List<Fighter> team) {
      if (!seen.add(team.map((f) => f.id).join('|'))) return;
      final result = const AverageSimulationEngine().run(
        team,
        raid,
        input.averages,
        input.synergies,
      );
      best.add(
        Candidate(
          team,
          result,
          input.objective.score(result, raid, input.weights),
        ),
      );
      count++;
      best.sort(_compare);
      final keep = input.hybrid ? max(input.limit * 3, 30) : input.limit;
      if (best.length > keep) best.removeLast();
    }

    SearchProgress theoreticalProgress() => SearchProgress(
      'Évaluation théorique',
      min(.58, count / input.budget * .58),
    );
    final ordered = lineups(input).iterator;
    final enumerationBudget = input.pool.length <= 7
        ? max(2520, input.budget)
        : max(120, input.budget ~/ 2);
    while (count < enumerationBudget && ordered.moveNext()) {
      register(ordered.current);
      if (count % 75 == 0) yield theoreticalProgress();
    }
    final exhaustive = count < enumerationBudget || !ordered.moveNext();
    if (!exhaustive) register(ordered.current);
    if (!exhaustive && best.isNotEmpty) {
      final available = {for (final f in input.pool) f.id: f};
      final mandatory = {...input.required, ...input.locked.values};
      final open = [
        for (var i = 0; i < 5; i++)
          if (!input.locked.containsKey(i)) i,
      ];
      for (
        var i = 0;
        i < input.budget * 3 && count < input.budget && open.isNotEmpty;
        i++
      ) {
        final team = List<Fighter>.of(best[random.nextInt(best.length)].team);
        final slot = open[random.nextInt(open.length)];
        if (random.nextBool() && open.length > 1) {
          final other = open[random.nextInt(open.length)];
          final first = team[slot];
          team[slot] = team[other];
          team[other] = first;
        } else if (!mandatory.contains(team[slot].id)) {
          final replacement = input.pool[random.nextInt(input.pool.length)];
          if (!team.any((f) => f.id == replacement.id)) {
            team[slot] = available[replacement.id]!;
          }
        }
        if (team.indexed.every(
              (entry) => input.allowedAt(entry.$2.id, entry.$1),
            ) &&
            team
                    .where(
                      (f) => f.world.toLowerCase() == input.world.toLowerCase(),
                    )
                    .length >=
                input.minimum) {
          register(team);
        }
        if (i % 75 == 0) yield theoreticalProgress();
      }
    }
    if (!input.hybrid || best.isEmpty) {
      yield SearchResult(best, exhaustive, count, false);
      return;
    }
    const validationOffset = 1187;
    final stages = [
      (min(50, input.samples), 0, .60, .17, max(input.limit + 4, 14)),
      (max(1, input.samples ~/ 3), 223, .77, .10, input.limit),
      (input.samples, validationOffset, .87, .13, input.limit),
    ];
    var candidates = best;
    for (final (samples, offset, start, span, limit) in stages) {
      final ranked = <Candidate>[];
      yield* _evaluate(candidates, input, samples, offset, start, span, ranked);
      ranked.sort(_compare);
      candidates = ranked.take(limit).toList();
    }
    yield SearchResult(candidates, exhaustive, count, true);
  }

  Iterable<SearchProgress> _evaluate(
    List<Candidate> candidates,
    SearchRequest input,
    int samples,
    int offset,
    double start,
    double span,
    List<Candidate> results,
  ) sync* {
    final raid = input.raid.against(
      input.pool,
      overrideSeed: input.raid.seed + offset,
    );
    for (final candidate in candidates) {
      yield SearchProgress(
        offset == 1187
            ? 'Validation sur des seeds indépendantes'
            : 'Simulation des finalistes',
        start + span * results.length / candidates.length,
      );
      final result = const MonteCarloSimulationEngine().run(
        candidate.team,
        raid,
        input.synergies,
        samples,
      );
      results.add(
        Candidate(
          candidate.team,
          result,
          input.objective.score(result, raid, input.weights),
        ),
      );
    }
  }

  static int _compare(Candidate a, Candidate b) {
    final score = b.score.compareTo(a.score);
    if (score != 0) return score;
    final kills = b.result.kills.compareTo(a.result.kills);
    if (kills != 0) return kills;
    final aDamage = a.result.total.damage;
    final bDamage = b.result.total.damage;
    final damage = bDamage.toStringAsFixed(6) == aDamage.toStringAsFixed(6)
        ? 0
        : bDamage.compareTo(aDamage);
    if (damage != 0) return damage;
    if (a.result.samples == 0 && a.result.win > 0 && b.result.win > 0) {
      return a.result.turns.compareTo(b.result.turns);
    }
    return 0;
  }
}
