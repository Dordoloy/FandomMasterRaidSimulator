import 'dart:math';
import 'models.dart';

class Metrics {
  double direct = 0,
      area = 0,
      status = 0,
      counter = 0,
      raw = 0,
      support = 0,
      attacks = 0,
      criticals = 0,
      counters = 0,
      turns = 0,
      heals = 0,
      shield = 0,
      avoided = 0,
      blocked = 0,
      transformed = 0,
      targets = 0;
  double get damage => direct + area + status + counter;
  void add(Metrics m, [double weight = 1]) {
    direct += m.direct * weight;
    area += m.area * weight;
    status += m.status * weight;
    counter += m.counter * weight;
    raw += m.raw * weight;
    support += m.support * weight;
    attacks += m.attacks * weight;
    criticals += m.criticals * weight;
    counters += m.counters * weight;
    turns += m.turns * weight;
    heals += m.heals * weight;
    shield += m.shield * weight;
    avoided += m.avoided * weight;
    blocked += m.blocked * weight;
    transformed += m.transformed * weight;
    targets += m.targets * weight;
  }
}

class Result {
  Result(
    this.cards, {
    this.kills = 0,
    this.waves = 0,
    this.win = 0,
    this.turns = 0,
    this.hp = 0,
    this.median = 0,
    this.p10 = 0,
    this.p90 = 0,
    this.deviation = 0,
    this.samples = 0,
    this.log = const [],
  });
  final Map<String, Metrics> cards;
  final double kills, waves, win, turns, hp, median, p10, p90, deviation;
  final int samples;
  final List<CombatEvent> log;
  late final Metrics total = Metrics()..addAll(cards.values);
}

extension on Metrics {
  void addAll(Iterable<Metrics> values) {
    for (final value in values) {
      add(value);
    }
  }
}

class CombatEvent {
  const CombatEvent(this.turn, this.message);
  final int turn;
  final String message;
}

bool alliedTarget(Target target) =>
    const {Target.ally, Target.allies, Target.injured}.contains(target);
bool isWorld(Fighter fighter, Synergy rule) =>
    fighter.world.toLowerCase() == rule.world.toLowerCase();

double attackBonus(double base, Iterable<(double, bool)> effects) {
  var sum = 0.0;
  var factor = 1.0;
  for (final (value, multiplicative) in effects) {
    if (multiplicative) {
      factor *= 1 + value;
    } else {
      sum += value;
    }
  }
  return max(0, base * (1 + sum) * factor);
}

double expectedCrit(double chance, double multiplier) =>
    1 + chance * (multiplier - 1);

class AverageSimulationEngine {
  const AverageSimulationEngine();
  Result run(
    List<Fighter> team,
    Raid raid,
    Averages config,
    List<Synergy> rules,
  ) {
    team = team.map((fighter) => fighter.withEngraving()).toList();
    final synergies = activeSynergies(team, rules);
    final cards = <String, Metrics>{};
    final assumptions = [
      for (var i = 0; i < team.length; i++) config.resolve(team[i], i),
    ];
    final attackCounts = assumptions
        .map((a) => max(0.0, a['attacks'] ?? 0))
        .toList();
    final totalAttacks = attackCounts.fold(0.0, (a, b) => a + b);
    final enemy = raid.enemyStats(team);
    final baseEnemyHp = enemy.hp;
    final remaining = List<double>.filled(raid.enemies, baseEnemyHp);
    var estimatedTurns = 0.0;
    double deal(int target, double amount) {
      final useful = min(remaining[target], amount);
      remaining[target] -= useful;
      return useful;
    }

    for (var i = 0; i < team.length; i++) {
      final fighter = team[i], a = assumptions[i];
      final m = cards.putIfAbsent(fighter.id, Metrics.new);
      final attackCount = attackCounts[i];
      final hits = max(0.0, a['hits'] ?? 0);
      final available = (a['enemies'] ?? 1).clamp(1, max(1, raid.enemies));
      final enemyHp = max(1.0, a['enemyHp'] ?? baseEnemyHp);
      final reach = (a['reach'] ?? 1).clamp(0, 1);
      final after = ((a['transformed'] ?? 0).clamp(0, 1) * reach).toDouble();
      final duration = max(0.0, a['duration'] ?? 0);
      final effectiveFighter = fighter.withCopiedOpponentAbility(
        raid.abilities,
      );
      final enemyFighter = Fighter(
        'enemy',
        'Adversaire',
        'Raid',
        enemy.attack,
        abilities: raid.abilities,
      ).withCopiedOpponentAbility(fighter.abilities);
      final enemySilence = CombatRules.silenceCoverage(
        effectiveFighter.abilities,
        max(attackCount, hits),
        targetActsFirst: true,
      );
      final allySilence = CombatRules.silenceCoverage(
        enemyFighter.abilities,
        max(attackCount, hits),
        targetActsFirst: !raid.enemyFirst,
      );
      final buffs = <(double, bool)>[
        for (final synergy in synergies)
          if (synergy.everyone || isWorld(fighter, synergy))
            (synergy.attack, raid.multiplicative),
      ];
      final supports = <String, List<(double, bool)>>{};
      final effects = <(Ability, Effect, double)>[];
      for (var sourceIndex = 0; sourceIndex < team.length; sourceIndex++) {
        final originalSource = team[sourceIndex];
        final source = sourceIndex <= i
            ? originalSource.withCopiedOpponentAbility(raid.abilities)
            : originalSource;
        final sourceAverages = assumptions[sourceIndex];
        for (final ability in source.abilities) {
          if (ability.requiresWorldAlly &&
              (sourceIndex < i ||
                  !ability.hasRequiredAlly(source, team.skip(i)))) {
            continue;
          }
          if (sourceIndex != i &&
              (!raid.reserveSupport || ability.presence != Presence.team)) {
            continue;
          }
          for (final effect in ability.effects) {
            final reserveAttackDebuff =
                sourceIndex > i &&
                ability.trigger == Trigger.alive &&
                effect.kind == Kind.attackDown;
            if (sourceIndex != i &&
                !alliedTarget(effect.target) &&
                !reserveAttackDebuff) {
              continue;
            }
            if (effect.target == Target.ally && sourceIndex == i) continue;
            var weight = ability.chance * effect.chance;
            if (sourceIndex == i) weight *= 1 - allySilence;
            if (ability.trigger == Trigger.evolution ||
                ability.trigger == Trigger.lowHealth) {
              weight *= ability.threshold;
            } else if (ability.trigger == Trigger.threshold ||
                (ability.transformed && !raid.growthBefore)) {
              weight *= after;
            }
            if (ability.limit > 0 &&
                effect.kind != Kind.attackOnce &&
                effect.kind != Kind.attackDown &&
                !(effect.kind.skipsTurn && ability.trigger == Trigger.entry) &&
                (effect.kind != Kind.burn || raid.burnStacks) &&
                ability.trigger != Trigger.threshold &&
                attackCount > 0) {
              weight = min(weight, ability.limit / attackCount);
            }
            if (effect.kind == Kind.attack ||
                effect.kind == Kind.attackOnce ||
                effect.kind == Kind.growth ||
                effect.kind == Kind.rage) {
              if (effect.kind == Kind.rage) weight *= min(i, effect.stacks);
              if (effect.kind == Kind.attackOnce) {
                final active = max(0.0, attackCount - effect.stacks + 1);
                weight *= attackCount <= 0
                    ? 0
                    : (effect.turns == 0
                              ? active
                              : min(active, effect.turns.toDouble())) /
                          attackCount;
              } else if (effect.turns > 0 && attackCount > 0) {
                weight *= min(1, duration / attackCount);
              }
              if (effect.kind == Kind.growth) {
                final slots = min(
                  effect.stacks.toDouble(),
                  max(0, (attackCount - 1) / 2),
                );
                weight *= slots;
              }
              if (alliedTarget(effect.target) &&
                  totalAttacks > 0 &&
                  !ability.requiresWorldAlly) {
                final elapsed = attackCounts.take(i).fold(0.0, (a, b) => a + b);
                final active = max(
                  0.0,
                  (sourceAverages['aura'] ?? 0) - elapsed,
                );
                weight *= attackCount == 0 ? 0 : min(1, active / attackCount);
              }
              final bonus = (
                effect.value * weight,
                effect.multiplicative ?? raid.multiplicative,
              );
              if (sourceIndex == i) {
                buffs.add(bonus);
              } else {
                supports.putIfAbsent(source.id, () => []).add(bonus);
              }
            } else if (sourceIndex == i || reserveAttackDebuff) {
              effects.add((ability, effect, weight));
            }
          }
        }
      }
      final allBuffs = [...buffs, ...supports.values.expand((buff) => buff)];
      final attack = attackBonus(fighter.attack, allBuffs);
      double damageAt(double multiplier) => CombatRules.hitDamage(
        attack,
        multiplier: multiplier,
        defense: raid.defense,
      );
      var crit = 1.0;
      final criticals = <CriticalRoll>[];
      for (final (_, e, w) in effects.where(
        (entry) => entry.$2.kind == Kind.critical,
      )) {
        final chance = w.clamp(0.0, 1.0);
        final strength = max(1.0, e.value);
        criticals.add((multiplier: strength, chance: chance));
        crit *= expectedCrit(chance, strength);
        m.criticals += attackCount * w;
      }
      m.attacks = attackCount;
      m.turns = max(attackCount, hits);
      final patterns = CombatRules.strikePatterns([
        for (final (ability, effect, chance) in effects)
          if (ability.trigger == Trigger.before && effect.kind == Kind.multiHit)
            (strikes: effect.stacks, strength: effect.value, chance: chance),
      ]).toList();
      double strikeDamage({bool critical = true}) =>
          CombatRules.expectedActionDamage(
            attack,
            raid.defense,
            patterns,
            critical ? criticals : const [],
          );

      var enemyDamageFactor = 1.0;
      for (final ability in enemyFighter.abilities) {
        if (!{Trigger.active, Trigger.alive}.contains(ability.trigger)) {
          continue;
        }
        for (final effect in ability.effects) {
          if (!{Target.self, Target.allies}.contains(effect.target)) continue;
          final chance = (ability.chance * effect.chance * (1 - enemySilence))
              .clamp(0.0, 1.0);
          if (effect.kind == Kind.dodge) enemyDamageFactor *= 1 - chance;
          if (effect.kind == Kind.resist) {
            enemyDamageFactor *= 1 - chance * effect.value.clamp(0.0, 1.0);
          }
        }
      }
      m.direct = attackCount * strikeDamage();
      for (final (_, effect, weight) in effects) {
        if (effect.kind == Kind.strongHit && attackCount > 0) {
          final chance = (weight * attackCount).clamp(0.0, 1.0);
          m.direct += chance * (damageAt(effect.value) - damageAt(1)) * crit;
        }
      }
      var primaryArea = 0.0, secondaryArea = 0.0, piercingArea = 0.0;
      var primaryStatus = 0.0, secondaryStatus = 0.0;
      var incomingAttackFactor = 1.0;
      for (final (ability, e, w) in effects) {
        switch (e.kind) {
          case Kind.area || Kind.pierce:
            final primary =
                e.target == Target.enemy || e.target == Target.enemies;
            final secondary =
                e.target == Target.others || e.target == Target.enemies;
            final damage =
                attackCount *
                strikeDamage(critical: raid.areaCrit) *
                e.value *
                w;
            if (primary) primaryArea += damage;
            if (secondary) {
              if (e.kind == Kind.pierce) {
                piercingArea += damage * min(1, available - 1);
              } else {
                secondaryArea += damage * (available - 1);
              }
            }
            m.targets +=
                attackCount *
                w *
                ((primary ? 1 : 0) +
                    (secondary
                        ? (e.kind == Kind.pierce
                              ? min(1, available - 1)
                              : available - 1)
                        : 0));
          case Kind.burn || Kind.poison:
            final proc = CombatRules.actionProcs(
              fighter.abilities,
              ability.trigger,
              w.clamp(0.0, 1.0),
              transformedShare: after,
            );
            final chance =
                (e.kind == Kind.burn
                    ? raid.burnStacks
                    : e.rule == StackRule.stack)
                ? proc.count
                : proc.chance;
            final amount = e.kind == Kind.burn
                ? enemyHp * e.value
                : switch (e.basis) {
                    Basis.fixed => e.value,
                    Basis.attack => fighter.attack * e.value,
                    Basis.health => enemyHp * e.value,
                    Basis.targetAttack => enemy.attack * e.value,
                    Basis.sourceHealth => fighter.maxHp * e.value,
                  };
            final lifetime = min(duration, e.turns.toDouble());
            var expectedTicks = attackCount * chance * lifetime;
            if (e.kind == Kind.burn) {
              if (!raid.burnStacks) {
                final patterns = ability.limit == 0
                    ? const <StrikePattern>[]
                    : ability.trigger == Trigger.before ||
                          ability.trigger == Trigger.after
                    ? CombatRules.fighterStrikePatterns(
                        fighter.abilities,
                        transformedShare: after,
                      ).toList()
                    : const [(strikes: 1, strength: 1.0, chance: 1.0)];
                double ticks(int turns) => CombatRules.refreshedEffectTurns(
                  attackCount,
                  turns,
                  proc.chance,
                  limit: ability.limit,
                  chancePerStrike: w.clamp(0.0, 1.0),
                  patterns: patterns,
                );
                final fullTurns = lifetime.floor();
                final fraction = lifetime - fullTurns;
                expectedTicks =
                    ticks(fullTurns) * (1 - fraction) +
                    (fraction == 0 ? 0 : ticks(fullTurns + 1) * fraction);
              }
              expectedTicks *= a['burn'] ?? 1;
            }
            final damage = amount * expectedTicks;
            if (e.target == Target.enemy || e.target == Target.enemies) {
              primaryStatus += damage;
              if (e.attackPenalty > 0 && hits > 0) {
                final uptime = (expectedTicks / hits).clamp(0, 1);
                incomingAttackFactor *= 1 - e.attackPenalty * uptime;
              }
            }
            if (e.target == Target.others || e.target == Target.enemies) {
              secondaryStatus += damage * (available - 1);
            }
          case Kind.attackDown
              when hits > 0 &&
                  (e.target == Target.enemy || e.target == Target.enemies):
            final opportunities = switch (ability.trigger) {
              Trigger.death => 0.0,
              Trigger.hit => hits,
              Trigger.before || Trigger.after => attackCount,
              Trigger.combat ||
              Trigger.entry ||
              Trigger.threshold ||
              Trigger.kill => 1.0,
              _ => max(attackCount, hits),
            };
            final activations = ability.limit > 0
                ? min(opportunities * w, ability.limit.toDouble())
                : opportunities * w;
            final coverage = e.turns == 0
                ? hits
                : min(duration, e.turns.toDouble());
            final uptime = (activations * coverage / hits).clamp(0.0, 1.0);
            incomingAttackFactor *= 1 - e.attackPenalty * uptime;
          case Kind.counter:
            m.counters += hits * w;
            m.counter +=
                hits *
                w *
                damageAt(
                  e.value * (a['counter'] ?? 1) * (raid.counterCrit ? crit : 1),
                );
          case Kind.transform:
            m.transformed = max(
              m.transformed,
              reach * ability.chance * e.chance,
            );
          case Kind.dodge || Kind.resist:
            m.avoided +=
                hits *
                CombatRules.hitDamage(enemy.attack, defense: fighter.defense) *
                w *
                (e.kind == Kind.dodge ? 1 : e.value);
          case Kind.freeze || Kind.stun:
            if (ability.trigger == Trigger.entry) {
              final targets = switch (e.target) {
                Target.enemies => available,
                Target.others => available - 1,
                Target.enemy => 1.0,
                _ => 0.0,
              };
              m.blocked += reach * w * targets * e.turns;
              break;
            }
            final proc = CombatRules.actionProcs(
              fighter.abilities,
              ability.trigger,
              w.clamp(0.0, 1.0),
              transformedShare: after,
            );
            m.blocked += attackCount * proc.chance * e.turns;
          default:
            break;
        }
      }
      m.direct *= enemyDamageFactor;
      if (incomingAttackFactor < 1) {
        m.avoided +=
            hits *
            (CombatRules.hitDamage(enemy.attack, defense: fighter.defense) -
                CombatRules.hitDamage(
                  enemy.attack * incomingAttackFactor,
                  defense: fighter.defense,
                ));
      }
      final incomingDamage = max(
        0.0,
        hits * CombatRules.hitDamage(enemy.attack, defense: fighter.defense) -
            m.avoided,
      );
      for (final (_, effect, weight) in effects) {
        if (effect.kind == Kind.reflect && effect.target == Target.self) {
          m.counter += incomingDamage * effect.value.clamp(0.0, 1.0) * weight;
        }
      }
      m.raw =
          m.direct +
          primaryArea +
          secondaryArea +
          piercingArea +
          primaryStatus +
          secondaryStatus +
          m.counter;
      final direct = m.direct, counter = m.counter;
      m.direct = m.area = m.status = m.counter = 0;
      final actions = max(attackCount, hits).ceil().clamp(1, 5000);
      final secondaryCount = max(0.0, available - 1);
      for (var step = 0; step < actions; step++) {
        final active = remaining.indexWhere((hp) => hp > 0);
        if (active < 0) break;
        estimatedTurns += max(attackCount, hits) / actions;
        final hit = direct / actions;
        final landed = deal(active, hit);
        m.direct += landed;
        if (raid.overflow && hit > landed) {
          final next = remaining.indexWhere((hp) => hp > 0);
          if (next >= 0) m.direct += deal(next, hit - landed);
        }
        m.area += deal(active, primaryArea / actions);
        m.status += deal(active, primaryStatus / actions);
        if (piercingArea > 0) {
          final next = remaining.indexWhere((hp) => hp > 0, active + 1);
          if (next >= 0) m.area += deal(next, piercingArea / actions);
        }
        if (secondaryArea > 0 || secondaryStatus > 0) {
          var targetsLeft = secondaryCount;
          for (
            var target = active + 1;
            target < remaining.length && targetsLeft > 0;
            target++
          ) {
            if (remaining[target] <= 0) continue;
            final weight = min(1, targetsLeft) / actions / secondaryCount;
            m.area += deal(target, secondaryArea * weight);
            m.status += deal(target, secondaryStatus * weight);
            targetsLeft--;
          }
        }
        final counterTarget = remaining.indexWhere((hp) => hp > 0);
        if (counterTarget >= 0) {
          m.counter += deal(counterTarget, counter / actions);
        }
      }
      for (final entry in supports.entries) {
        final without = max(
          0.0,
          CombatRules.hitDamage(
            attackBonus(fighter.attack, [
              ...buffs,
              ...supports.entries
                  .where((other) => other.key != entry.key)
                  .expand((other) => other.value),
            ]),
            defense: raid.defense,
          ),
        );
        final baseline = damageAt(1);
        final impact = baseline == 0
            ? 0.0
            : max(0.0, 1 - without / baseline) *
                  (m.direct + m.area + m.counter);
        cards.putIfAbsent(entry.key, Metrics.new).support += impact;
      }
      final steal = effects.fold(0.0, (total, entry) {
        final (ability, effect, weight) = entry;
        return effect.kind == Kind.lifeSteal &&
                effect.target == Target.self &&
                {Trigger.active, Trigger.alive}.contains(ability.trigger)
            ? total + effect.value.clamp(0.0, 1.0) * weight
            : total;
      });
      if (steal > 0) {
        final damageTaken = max(
          0.0,
          hits * CombatRules.hitDamage(enemy.attack, defense: fighter.defense) -
              m.avoided,
        );
        m.heals += min(damageTaken, m.damage * steal);
      }
    }
    final kills = remaining.where((hp) => hp <= 0).length;
    return Result(
      cards,
      kills: kills.toDouble(),
      win: kills == raid.enemies ? 1 : 0,
      turns: estimatedTurns,
    );
  }
}

class _Unit {
  _Unit(this.card, this.side, this.maxHp) : hp = maxHp;
  final Fighter card;
  final int side;
  final double maxHp;
  final metrics = Metrics();
  final activations = <int, int>{};
  double hp;
  bool transformed = false, entered = false, dead = false;
  int frontTurns = 0;
  final effects = <_Applied>[];
  final auraRolls = <int, (int, bool)>{};
  final activatedTeamGuards = <int>{};
  final copiedAbilities = <Ability>[];
  List<Ability> get abilities => [...card.abilities, ...copiedAbilities];
}

class _Applied {
  _Applied(
    this.effect,
    this.source,
    this.key, {
    this.value = 0,
    this.appliedAtEndOfTurn,
  }) : turns = effect.turns;
  final Effect effect;
  final _Unit source;
  final int key;
  final int? appliedAtEndOfTurn;
  double value;
  int turns;
}

class _Attack {
  final effects = <_Applied>[];
}

class MonteCarloSimulationEngine {
  const MonteCarloSimulationEngine();
  Result run(
    List<Fighter> team,
    Raid raid,
    List<Synergy> rules,
    int samples, {
    bool trace = false,
  }) {
    if (samples <= 0) throw ArgumentError.value(samples, 'samples');
    team = team.map((fighter) => fighter.withEngraving()).toList();
    final seeds = Random(raid.seed);
    final totals = {for (final fighter in team) fighter.id: Metrics()};
    final results = <double>[];
    var kills = 0.0, waves = 0.0, win = 0.0, turns = 0.0, hp = 0.0;
    List<CombatEvent> log = const [];
    final synergies = activeSynergies(team, rules);
    for (var i = 0; i < samples; i++) {
      final battle = _Battle(
        team,
        raid,
        synergies,
        Random(i == 0 ? raid.seed : seeds.nextInt(1 << 30)),
        trace && i == 0,
      )..play();
      kills += battle.kills;
      waves += battle.waves;
      win += battle.waves == raid.waves ? 1 : 0;
      turns += battle.turn;
      hp += battle.sides[0].fold(0.0, (sum, u) => sum + u.hp);
      var damage = 0.0;
      for (final u in battle.sides[0]) {
        totals[u.card.id]!.add(u.metrics, 1 / samples);
        damage += u.metrics.damage;
      }
      results.add(damage);
      if (i == 0) log = battle.log;
    }
    results.sort();
    final mean = results.fold(0.0, (a, b) => a + b) / samples;
    double percentile(double p) {
      final index = (results.length - 1) * p;
      return results[index.floor()] +
          (results[index.ceil()] - results[index.floor()]) *
              (index - index.floor());
    }

    return Result(
      totals,
      kills: kills / samples,
      waves: waves / samples,
      win: win / samples,
      turns: turns / samples,
      hp: hp / samples,
      median: percentile(.5),
      p10: percentile(.1),
      p90: percentile(.9),
      deviation: sqrt(
        results.fold(0.0, (sum, d) => sum + pow(d - mean, 2)) / samples,
      ),
      samples: samples,
      log: log,
    );
  }
}

class _Battle {
  _Battle(
    List<Fighter> fighters,
    this.raid,
    this.synergies,
    this.random,
    this.trace,
  ) : enemy = raid.enemyStats(fighters),
      sides = [fighters.map((f) => _Unit(f, 0, f.maxHp)).toList(), []];
  final Raid raid;
  final ({double attack, double hp}) enemy;
  final List<Synergy> synergies;
  final Random random;
  final bool trace;
  final List<List<_Unit>> sides;
  final log = <CombatEvent>[];
  int turn = 0, kills = 0, waves = 0;
  bool roll(double p) => p >= 1 || (p > 0 && random.nextDouble() < p);
  void note(String message) {
    if (trace) log.add(CombatEvent(turn, message));
  }

  _Unit? front(int side) =>
      sides[side].where((u) => u.hp > 0 && !u.dead).firstOrNull;
  String hpLabel(_Unit u) =>
      '${u.card.name} ${u.hp.round()}/${u.maxHp.round()} PV';

  void play() {
    for (
      var wave = 0;
      wave < raid.waves && front(0) != null && turn < raid.turns;
      wave++
    ) {
      final multiplier = pow(1 + raid.growth, wave).toDouble();
      sides[1] = List.generate(
        raid.enemies,
        (i) => _Unit(
          Fighter(
            'e$i',
            'Adversaire ${i + 1}',
            'Raid',
            enemy.attack * multiplier,
            defense: raid.defense * multiplier,
            abilities: raid.abilities,
          ),
          1,
          max(1, enemy.hp * multiplier),
        ),
      );
      if (trace) note('Vague ${wave + 1}');
      if (wave == 0) events(0, Trigger.combat);
      events(1, Trigger.combat);
      while (front(0) != null && front(1) != null && turn < raid.turns) {
        turn++;
        entries();
        if (front(0) == null || front(1) == null) break;
        if (trace) note('${hpLabel(front(0)!)} · ${hpLabel(front(1)!)}');
        front(0)!.frontTurns++;
        front(1)!.frontTurns++;
        for (final side in [0, 1]) {
          for (final u in sides[side].where((u) => u.hp > 0 && !u.dead)) {
            u.metrics.turns++;
          }
          events(side, Trigger.alive);
          events(side, Trigger.active);
          events(side, Trigger.turn);
        }
        final allyFirst = modifiers(
          front(0)!,
          Kind.initiative,
        ).any((e) => roll(e.effect.chance));
        final enemyFirst = modifiers(
          front(1)!,
          Kind.initiative,
        ).any((e) => roll(e.effect.chance));
        final enemyStarts = allyFirst == enemyFirst
            ? raid.enemyFirst
            : enemyFirst;
        for (final side in enemyStarts ? [1, 0] : [0, 1]) {
          entries();
          final source = front(side), target = front(1 - side);
          if (source == null || target == null) break;
          final controls = source.effects
              .where((s) => s.effect.kind.skipsTurn)
              .toList();
          if (controls.isNotEmpty) {
            controls.first.source.metrics.blocked++;
            for (final status in controls) {
              if (--status.turns <= 0) source.effects.remove(status);
            }
            note(
              '${source.card.name} passe son tour (${controls.first.effect.kind.label.toLowerCase()})',
            );
          } else {
            strikeTurn(source, target);
          }
          for (final status in source.effects.toList()) {
            if (status.effect.kind == Kind.silence && --status.turns <= 0) {
              source.effects.remove(status);
            }
          }
        }
        for (final side in [0, 1]) {
          events(side, Trigger.end);
          for (final u in sides[side]) {
            if (u.hp <= 0 || u.dead) continue;
            for (final status in u.effects.toList()) {
              if (!_valid(status)) {
                u.effects.remove(status);
                continue;
              }
              if (status.effect.kind.skipsTurn ||
                  status.effect.kind == Kind.silence) {
                continue;
              }
              if (status.effect.kind == Kind.burn ||
                  status.effect.kind == Kind.poison) {
                harm(status.source, u, status.value, Kind.burn);
              }
              if (status.turns > 0 &&
                  status.appliedAtEndOfTurn != turn &&
                  --status.turns == 0) {
                u.effects.remove(status);
              }
              if (u.dead) break;
            }
          }
        }
      }
      if (front(1) == null) waves++;
    }
  }

  void entries() {
    for (final side in [0, 1]) {
      final unit = front(side);
      if (unit != null && !unit.entered) {
        unit.entered = true;
        note('En combat · ${hpLabel(unit)}');
        fire(unit, Trigger.entry);
      }
    }
  }

  void events(int side, Trigger event) {
    for (final u in sides[side]) {
      if (u.hp > 0 && !u.dead) fire(u, event);
    }
  }

  bool eligible(_Unit source, Ability ability, {bool reserveHealing = false}) {
    if (source.effects.any(
      (status) => status.effect.kind == Kind.silence && _valid(status),
    )) {
      return false;
    }
    if (ability.requiresWorldAlly &&
        !ability.hasRequiredAlly(
          source.card,
          sides[source.side]
              .where((ally) => ally.hp > 0 && !ally.dead)
              .map((ally) => ally.card),
        )) {
      return false;
    }
    if (ability.transformed &&
        !source.transformed &&
        !(raid.growthBefore &&
            ability.effects.every((e) => e.kind == Kind.growth))) {
      return false;
    }
    if (ability.trigger == Trigger.lowHealth &&
        source.hp >= source.maxHp * ability.threshold) {
      return false;
    }
    if (ability.trigger == Trigger.active ||
        ability.trigger == Trigger.lowHealth) {
      return front(source.side) == source;
    }
    if ((reserveHealing || ability.presence == Presence.team) &&
        (raid.reserveSupport || ability.trigger == Trigger.combat)) {
      return true;
    }
    return front(source.side) == source || (source.entered && source.hp <= 0);
  }

  List<_Unit> targets(
    _Unit source,
    Target target, [
    _Unit? opponent,
    bool allowReserve = true,
  ]) {
    Iterable<_Unit> friendly() => allowReserve
        ? sides[source.side].where((u) => u.hp > 0 && !u.dead)
        : [?front(source.side)];
    Iterable<_Unit> enemies() =>
        sides[1 - source.side].where((u) => u.hp > 0 && !u.dead);
    return switch (target) {
      Target.self => [source],
      Target.ally => friendly().where((u) => u != source).take(1).toList(),
      Target.allies => friendly().toList(),
      Target.injured =>
        (friendly().toList()
              ..sort((a, b) => (a.hp / a.maxHp).compareTo(b.hp / b.maxHp)))
            .take(1)
            .toList(),
      Target.enemy =>
        opponent != null
            ? (opponent.hp > 0 ? [opponent] : [])
            : enemies().take(1).toList(),
      Target.enemies => enemies().toList(),
      Target.others =>
        opponent == null
            ? enemies().skip(1).toList()
            : enemies().where((u) => u != opponent).toList(),
    };
  }

  Iterable<_Applied> modifiers(_Unit unit, Kind kind) sync* {
    for (final a in unit.effects) {
      if (a.effect.kind == kind && _valid(a)) yield a;
    }
    for (final source in sides[unit.side]) {
      for (final (abilityIndex, ability) in source.abilities.indexed) {
        if (kind == Kind.resist &&
            source.hp > 0 &&
            !source.dead &&
            !source.effects.any(
              (status) => status.effect.kind == Kind.silence && _valid(status),
            )) {
          for (final (effectIndex, effect) in ability.effects.indexed) {
            final key = (abilityIndex << 16) + effectIndex;
            if (effect.kind == Kind.teamGuardAfterLoss &&
                source.activatedTeamGuards.contains(key) &&
                effect.target == Target.allies &&
                targets(source, Target.allies).contains(unit)) {
              yield _Applied(
                Effect(Kind.resist, value: effect.value),
                source,
                key,
                value: effect.value,
              );
            }
          }
        }
        if (ability.trigger != Trigger.active &&
            ability.trigger != Trigger.lowHealth &&
            ability.trigger != Trigger.alive) {
          continue;
        }
        for (final (effectIndex, effect) in ability.effects.indexed) {
          final afterDeath =
              source.dead &&
              !ability.requiresWorldAlly &&
              (raid.auraPersists || effect.persistent) &&
              ability.trigger == Trigger.alive;
          if (!_passiveKinds.contains(kind) ||
              effect.kind != kind ||
              (!afterDeath &&
                  (source.hp <= 0 ||
                      source.dead ||
                      !eligible(source, ability)))) {
            continue;
          }
          if (effect.target == Target.self
              ? source != unit
              : !targets(source, effect.target).contains(unit)) {
            continue;
          }
          final key = (abilityIndex << 16) + effectIndex;
          final chance = effect.chance * ability.chance;
          final attackAura = kind == Kind.attack;
          if (attackAura && chance < 1) {
            final cached = source.auraRolls[key];
            if (cached == null || cached.$1 != turn) {
              source.auraRolls[key] = (turn, roll(chance));
            }
            if (!source.auraRolls[key]!.$2) continue;
          }
          final value = effect.value;
          yield _Applied(
            Effect(
              kind,
              chance: attackAura ? 1 : chance,
              value: effect.value,
              multiplicative: effect.multiplicative,
            ),
            source,
            key,
            value: value,
          );
        }
      }
    }
  }

  static const _passiveKinds = {
    Kind.attack,
    Kind.critical,
    Kind.dodge,
    Kind.resist,
    Kind.reflect,
    Kind.lifeSteal,
    Kind.initiative,
    Kind.rage,
    Kind.teamGuardAfterLoss,
    Kind.area,
    Kind.pierce,
    Kind.controlResist,
  };

  bool _valid(_Applied status) {
    if (!status.source.dead ||
        status.effect.persistent ||
        status.effect.kind == Kind.shield) {
      return true;
    }
    if (status.effect.kind == Kind.burn) return raid.burnPersists;
    if (status.effect.kind == Kind.attack ||
        status.effect.kind == Kind.growth) {
      return raid.auraPersists;
    }
    return false;
  }

  double power(_Unit unit, {_Unit? without}) => attackBonus(unit.card.attack, [
    for (final synergy in synergies)
      if (unit.side == 0 && (synergy.everyone || isWorld(unit.card, synergy)))
        (synergy.attack, raid.multiplicative),
    for (final a in [
      ...modifiers(unit, Kind.attack),
      ...modifiers(unit, Kind.attackOnce),
      ...modifiers(unit, Kind.growth),
    ])
      if (a.source != without)
        (
          a.value * a.effect.chance,
          a.effect.multiplicative ?? raid.multiplicative,
        ),
    for (final status in unit.effects)
      if (status.effect.attackPenalty > 0 && _valid(status))
        (-status.effect.attackPenalty, true),
  ]);

  double magnitude(Effect e, _Unit source, _Unit target) =>
      e.value *
      switch (e.basis) {
        Basis.fixed => 1,
        Basis.attack => power(source),
        Basis.health => target.maxHp,
        Basis.targetAttack => power(target),
        Basis.sourceHealth => source.maxHp,
      };

  void fire(
    _Unit source,
    Trigger event, {
    _Unit? opponent,
    _Attack? attack,
    bool allowCounter = false,
    bool counterAttack = false,
    double? healthRatio,
    int? onlyAbility,
  }) {
    final abilities = source.abilities;
    for (var i = 0; i < abilities.length; i++) {
      if (onlyAbility != null && i != onlyAbility) continue;
      final a = abilities[i];
      final count = source.activations[i] ?? 0;
      if (a.trigger != event ||
          (a.limit > 0 && count >= a.limit) ||
          (event.atHealthThreshold &&
              (healthRatio ?? source.hp / source.maxHp) >= a.threshold)) {
        continue;
      }
      final regularEffects = eligible(source, a);
      if (event == Trigger.turn &&
          a.effects.any(
            (e) => e.kind == Kind.attackOnce && source.frontTurns < e.stacks,
          )) {
        continue;
      }
      if ((!regularEffects &&
              !(a.effects.any(a.healsFromReserve) &&
                  eligible(source, a, reserveHealing: true))) ||
          !roll(a.chance)) {
        continue;
      }
      var activated = false;
      for (var j = 0; j < a.effects.length; j++) {
        final e = a.effects[j];
        if (counterAttack && e.kind == Kind.strongHit) continue;
        if (e.kind == Kind.multiHit) continue;
        if (!regularEffects && !a.healsFromReserve(e)) continue;
        if (e.kind == Kind.heal && (source.hp <= 0 || source.dead)) continue;
        if ((event == Trigger.active || event == Trigger.alive) &&
            _passiveKinds.contains(e.kind)) {
          continue;
        }
        if (!roll(e.chance)) continue;
        final key = (i << 16) + j;
        if (attack != null &&
            {
              Kind.area,
              Kind.pierce,
              Kind.critical,
              Kind.strongHit,
            }.contains(e.kind)) {
          attack.effects.add(
            _Applied(
              Effect(e.kind, target: e.target),
              source,
              key,
              value: e.value,
            ),
          );
          activated = true;
          continue;
        }
        for (final target in targets(
          source,
          e.target,
          opponent,
          e.kind != Kind.heal || raid.reserveHeal,
        )) {
          if (e.kind.skipsTurn &&
              modifiers(target, Kind.controlResist).any(
                (modifier) => roll(modifier.value * modifier.effect.chance),
              )) {
            continue;
          }
          switch (e.kind) {
            case Kind.copyOpponent:
              final enemy = opponent ?? front(1 - source.side);
              final copied = enemy?.abilities
                  .where(
                    (ability) =>
                        ability.effects.isNotEmpty &&
                        ability.effects.every(
                          (effect) => effect.kind != Kind.copyOpponent,
                        ),
                  )
                  .firstOrNull;
              if (copied != null) {
                source.copiedAbilities.add(copied);
                note('${source.card.name} copie ${copied.name}');
                if (copied.trigger == Trigger.entry) {
                  fire(
                    source,
                    Trigger.entry,
                    opponent: enemy,
                    onlyAbility: source.abilities.length - 1,
                  );
                }
              }
            case Kind.heal || Kind.shield:
              final amount = max(0.0, magnitude(e, source, target));
              if (e.kind == Kind.heal) {
                heal(source, target, amount);
              } else {
                if (!apply(target, source, e, key, amount)) continue;
                note(
                  '${target.card.name} reçoit un bouclier de ${amount.round()}',
                );
              }
            case Kind.revive:
              if (target.hp > 0) continue;
              target.hp = (target.maxHp * e.value).clamp(0, target.maxHp);
              if (target.hp > 0) {
                note('${target.card.name} ressuscite · ${hpLabel(target)}');
              }
            case Kind.transform:
              if (target.transformed) continue;
              target.transformed = true;
              source.metrics.transformed = 1;
              note('${target.card.name} se transforme');
            case Kind.cleanse:
              target.effects.removeWhere(
                (applied) => e.cleanses.contains(applied.effect.kind),
              );
            case Kind.counter:
              if (!allowCounter || (source.hp <= 0 && !raid.lethalCounter)) {
                continue;
              }
              source.metrics.counters++;
              strike(source, target, counter: e.value);
            default:
              final value = switch (e.kind) {
                Kind.burn => e.value * target.maxHp,
                Kind.poison => magnitude(e, source, target),
                _ => e.value,
              };
              if (!apply(
                target,
                source,
                e,
                key,
                value,
                appliedAtEndOfTurn:
                    (e.kind == Kind.attackDown && event == Trigger.end) ||
                        e.kind == Kind.silence
                    ? turn
                    : null,
              )) {
                continue;
              }
          }
          activated = true;
        }
      }
      if (activated) {
        source.activations[i] = count + 1;
        note('${source.card.name} · ${a.name}');
      }
    }
  }

  bool apply(
    _Unit target,
    _Unit source,
    Effect effect,
    int key,
    double value, {
    int? appliedAtEndOfTurn,
  }) {
    final existing = target.effects
        .where((f) => f.source == source && f.key == key)
        .toList();
    final rule = effect.kind == Kind.burn
        ? (raid.burnStacks ? StackRule.stack : StackRule.refresh)
        : effect.rule;
    if (existing.isNotEmpty) {
      if (rule == StackRule.ignore) return false;
      if (rule == StackRule.refresh) {
        target.effects.removeWhere(existing.contains);
      }
      if (rule == StackRule.stack && existing.length >= effect.stacks) {
        return false;
      }
    }
    final applied = Effect(
      effect.kind,
      target: effect.target,
      value: effect.value,
      turns: effect.turns,
      persistent: effect.persistent,
      multiplicative: effect.multiplicative,
      attackReduction: effect.attackReduction,
    );
    target.effects.add(
      _Applied(
        applied,
        source,
        key,
        value: value,
        appliedAtEndOfTurn: appliedAtEndOfTurn,
      ),
    );
    return true;
  }

  void strikeTurn(_Unit source, _Unit target) {
    final strikes = [
      for (final ability in source.abilities)
        if (ability.trigger == Trigger.before && eligible(source, ability))
          for (final effect in ability.effects)
            if (effect.kind == Kind.multiHit) (ability.chance, effect),
    ];
    final multiple = strikes
        .where((entry) => roll(entry.$1 * entry.$2.chance))
        .firstOrNull
        ?.$2;
    if (multiple == null) {
      strike(source, target);
      return;
    }
    for (var i = 0; i < max(1, multiple.stacks) && source.hp > 0; i++) {
      final current = front(1 - source.side);
      if (current == null) break;
      strike(source, current, multiplier: multiple.value, countAction: i == 0);
    }
  }

  void strike(
    _Unit source,
    _Unit target, {
    double? counter,
    double multiplier = 1,
    bool countAction = true,
  }) {
    final attack = _Attack();
    if (counter == null || raid.counterCrit) {
      fire(
        source,
        Trigger.before,
        opponent: target,
        attack: attack,
        counterAttack: counter != null,
      );
    }
    if (counter == null && countAction) source.metrics.attacks++;
    final raw = CombatRules.hitDamage(
      power(source),
      multiplier:
          counter ??
          multiplier *
              attack.effects
                  .where((a) => a.effect.kind == Kind.strongHit)
                  .fold(1.0, (v, a) => v * a.value),
    );
    var critical = 1.0;
    if (counter == null || raid.counterCrit) {
      for (final a in [
        ...attack.effects.where((a) => a.effect.kind == Kind.critical),
        ...modifiers(source, Kind.critical),
      ]) {
        if (roll(a.effect.chance)) critical *= a.value;
      }
    }
    if (critical > 1) {
      source.metrics.criticals++;
      note('${source.card.name} · coup critique ×$critical');
    }
    final secondaries = counter == null
        ? [
            ...attack.effects.where((a) => a.effect.kind == Kind.area),
            ...attack.effects.where((a) => a.effect.kind == Kind.pierce),
            ...modifiers(source, Kind.area),
            ...modifiers(source, Kind.pierce),
          ]
        : <_Applied>[];
    final impacted = [
      for (final a in secondaries)
        if (roll(a.effect.chance))
          (
            a,
            a.effect.kind == Kind.pierce
                ? targets(source, Target.others, target).take(1).toList()
                : targets(source, a.effect.target, target),
          ),
    ];
    final damage = max(0.0, raw * critical - target.card.defense);
    if (modifiers(
      target,
      Kind.dodge,
    ).any((effect) => roll(effect.effect.chance))) {
      target.metrics.avoided += damage;
      note('${target.card.name} esquive');
      return;
    }
    final before = target.hp;
    final rawBefore = source.metrics.raw;
    final dealt = harm(
      source,
      target,
      damage,
      counter == null ? Kind.attack : Kind.counter,
      deferDeath: true,
    );
    final excess = source.metrics.raw - rawBefore - before;
    final supporters = {
      for (final kind in [Kind.attack, Kind.growth])
        ...modifiers(
          source,
          kind,
        ).map((a) => a.source).where((u) => u != source),
    };
    final baselines = {
      for (final ally in supporters)
        ally: CombatRules.hitDamage(
          power(source, without: ally),
          multiplier: counter ?? multiplier,
        ),
    };
    if (counter == null) fire(source, Trigger.after, opponent: target);
    if (counter == null) {
      fire(target, Trigger.hit, opponent: source, allowCounter: true);
    }
    settle(source, target);
    attribute(dealt, damage, critical, target.card.defense, baselines);
    if (raid.overflow && counter == null && target.dead && excess > 0) {
      final next = front(target.side);
      if (next != null) {
        // This damage is already included in the original hit's raw total.
        source.metrics.raw -= excess;
        final transferred = harm(source, next, excess, Kind.attack);
        attribute(
          transferred,
          damage,
          critical,
          target.card.defense,
          baselines,
        );
      }
    }
    for (final (a, list) in impacted) {
      for (final enemy in list) {
        if (enemy.hp <= 0 || enemy.dead) continue;
        source.metrics.targets++;
        final factor = raid.areaCrit ? critical : 1.0;
        final areaBase = max(0.0, raw * factor - target.card.defense);
        final areaDamage = harm(source, enemy, areaBase * a.value, Kind.area);
        attribute(areaDamage, areaBase, factor, target.card.defense, baselines);
      }
    }
  }

  void attribute(
    double useful,
    double nominal,
    double multiplier,
    double defense,
    Map<_Unit, double> baselines,
  ) {
    if (useful <= 0 || nominal <= 0) return;
    for (final entry in baselines.entries) {
      final baseline = max(0.0, entry.value * multiplier - defense);
      entry.key.metrics.support += useful * max(0.0, 1 - baseline / nominal);
    }
  }

  double harm(
    _Unit source,
    _Unit target,
    double damage,
    Kind kind, {
    bool deferDeath = false,
  }) {
    if (target.hp <= 0 || target.dead) return 0;
    final reflectors =
        kind == Kind.attack || kind == Kind.counter || kind == Kind.area
        ? modifiers(target, Kind.reflect).toList()
        : <_Applied>[];
    var amount = damage;
    for (final a in modifiers(target, Kind.resist)) {
      if (roll(a.effect.chance)) amount *= 1 - a.value.clamp(0, 1);
    }
    target.metrics.avoided += damage - amount;
    for (final pool in modifiers(target, Kind.shield).toList()) {
      final absorbed = min(pool.value, amount);
      pool.value -= absorbed;
      pool.source.metrics.shield += absorbed;
      amount -= absorbed;
      if (pool.value <= 0) target.effects.remove(pool);
      if (amount <= 0) break;
    }
    final before = target.hp;
    final useful = min(before, amount);
    target.hp -= useful;
    if (!raid.lateTransform && target.hp > 0) fireThresholds(target);
    final m = source.metrics;
    m.raw += amount;
    switch (kind) {
      case Kind.area:
        m.area += useful;
      case Kind.burn:
        m.status += useful;
      case Kind.counter || Kind.reflect:
        m.counter += useful;
      default:
        m.direct += useful;
    }
    if (trace) {
      note(
        '${source.card.name} inflige ${useful.round()} dégâts${kind == Kind.attack ? '' : ' (${kind.label.toLowerCase()})'} · ${hpLabel(target)}',
      );
    }
    if (kind != Kind.reflect &&
        useful > 0 &&
        source.side != target.side &&
        !source.dead &&
        source.hp > 0 &&
        source.hp < source.maxHp) {
      for (final steal in modifiers(source, Kind.lifeSteal)) {
        if (roll(steal.effect.chance)) {
          heal(source, source, useful * steal.value.clamp(0.0, 1.0));
        }
      }
    }
    if (useful > 0 && source.hp > 0 && !source.dead) {
      for (final reflector in reflectors) {
        if (roll(reflector.effect.chance)) {
          harm(
            target,
            source,
            useful * reflector.value.clamp(0.0, 1.0),
            Kind.reflect,
          );
        }
      }
    }
    if (!deferDeath) settle(source, target);
    return useful;
  }

  void heal(_Unit source, _Unit target, double amount) {
    final healed = min(amount, target.maxHp - target.hp);
    source.metrics.heals += healed;
    target.hp += healed;
    if (trace && healed > 0) {
      note('${target.card.name} récupère ${healed.round()} PV');
    }
  }

  void settle(_Unit source, _Unit target) {
    if (target.dead) return;
    if (target.hp > 0) {
      if (raid.lateTransform) fireThresholds(target);
      return;
    }
    fire(target, Trigger.death, opponent: source);
    if (target.hp > 0) return;
    target.dead = true;
    for (final ally in sides[target.side]) {
      if (ally == target || ally.dead || ally.hp <= 0) continue;
      for (final (abilityIndex, ability) in ally.abilities.indexed) {
        for (final (effectIndex, effect) in ability.effects.indexed) {
          if (effect.kind != Kind.rage ||
              !roll(ability.chance * effect.chance)) {
            if (effect.kind == Kind.teamGuardAfterLoss &&
                roll(ability.chance * effect.chance)) {
              ally.activatedTeamGuards.add((abilityIndex << 16) + effectIndex);
            }
            continue;
          }
          final key = (abilityIndex << 16) + effectIndex;
          apply(
            ally,
            ally,
            Effect(
              Kind.attack,
              value: effect.value,
              stacks: effect.stacks,
              rule: StackRule.stack,
            ),
            key,
            effect.value,
          );
        }
      }
    }
    if (target.side == 1) kills++;
    note('${target.card.name} est éliminé');
    if (source.hp > 0) fire(source, Trigger.kill, opponent: target);
  }

  void fireThresholds(_Unit target) {
    final ratio = target.hp / target.maxHp;
    fire(target, Trigger.threshold);
    fire(target, Trigger.evolution, healthRatio: ratio);
  }
}
