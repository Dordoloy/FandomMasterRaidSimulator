import 'dart:math';
import 'models.dart';
import 'simulation.dart' show attackBonus, isWorld;

typedef _AttackProfile = ({
  List<(double, bool)> buffs,
  List<CriticalRoll> criticals,
  List<StrikePattern> patterns,
});
typedef PlacementForecast = ({
  Map<String, double> attacks,
  Map<String, Map<Ability, double>> thresholdUptimes,
  double reserveHealing,
});

class PlacementEstimate {
  const PlacementEstimate(
    this.order,
    this.base,
    this.personal,
    this.area,
    this.collective, {
    this.reserveHealing = 0,
    this.missedReserveHeals = 0,
  });

  final List<Fighter> order;
  final double base, personal, area, collective;
  final double reserveHealing;
  final int missedReserveHeals;
  double get total => base + personal + area + collective;
}

class PlacementEngine {
  const PlacementEngine();

  static const scoreTolerance = .000001;

  Set<String> reserveHealers(Iterable<Fighter> cards, Raid raid) => {
    if (raid.reserveSupport)
      for (final card in cards)
        if (card.abilities.any(
          (ability) =>
              !ability.transformed &&
              !ability.requiresWorldAlly &&
              ability.chance > 0 &&
              ability.effects.any(
                (effect) =>
                    ability.healsFromReserve(effect) &&
                    effect.value > 0 &&
                    effect.chance > 0,
              ),
        ))
          card.id,
  };

  static int compareEstimates(PlacementEstimate a, PlacementEstimate b) {
    final coverage = a.missedReserveHeals.compareTo(b.missedReserveHeals);
    if (coverage != 0) return coverage;
    if ((a.total - b.total).abs() > scoreTolerance) {
      return b.total.compareTo(a.total);
    }
    if ((a.reserveHealing - b.reserveHealing).abs() > scoreTolerance) {
      return b.reserveHealing.compareTo(a.reserveHealing);
    }
    return 0;
  }

  static const personalTriggers = {
    Trigger.combat,
    Trigger.entry,
    Trigger.turn,
    Trigger.before,
    Trigger.threshold,
    Trigger.evolution,
    Trigger.lowHealth,
    Trigger.alive,
    Trigger.active,
  };

  bool transforms(Fighter fighter) => fighter.abilities.any(
    (ability) => ability.trigger == Trigger.threshold || ability.transformed,
  );

  bool hasTimedAura(Fighter fighter) => _auras(fighter).isNotEmpty;

  List<PlacementEstimate> compare(
    List<Fighter> lineup,
    String movedId, {
    Map<String, double> attacks = const {},
    Map<String, double> Function(List<Fighter>)? attacksForOrder,
    PlacementForecast Function(List<Fighter>)? forecastForOrder,
    Set<String> reserveHealers = const {},
    required Map<String, double> transformed,
    required List<Synergy> synergies,
    double? enemyHp,
    Raid raid = const Raid(),
  }) {
    final moved = lineup.where((fighter) => fighter.id == movedId).single;
    final others = lineup.where((fighter) => fighter.id != movedId).toList();
    final active = activeSynergies(lineup, synergies);
    return List.generate(lineup.length, (position) {
      final order = [...others]..insert(position, moved);
      final forecast = forecastForOrder?.call(order);
      return _estimate(
        order,
        forecast?.attacks ?? attacksForOrder?.call(order) ?? attacks,
        transformed,
        active,
        enemyHp,
        raid,
        forecast?.thresholdUptimes ?? const {},
        forecast?.reserveHealing ?? 0,
        reserveHealers,
      );
    });
  }

  ({PlacementEstimate best, int evaluated, int tied}) bestOrder(
    List<Fighter> lineup, {
    Map<String, double> attacks = const {},
    Map<String, double> Function(List<Fighter>)? attacksForOrder,
    PlacementForecast Function(List<Fighter>)? forecastForOrder,
    Set<String> reserveHealers = const {},
    required Map<String, double> transformed,
    required List<Synergy> synergies,
    double? enemyHp,
    Raid raid = const Raid(),
  }) {
    final active = activeSynergies(lineup, synergies);
    // Enumeration starts with the current order, favoring it when it ties.
    final candidates = permutations(lineup).map((order) {
      final forecast = forecastForOrder?.call(order);
      return _estimate(
        order,
        forecast?.attacks ?? attacksForOrder?.call(order) ?? attacks,
        transformed,
        active,
        enemyHp,
        raid,
        forecast?.thresholdUptimes ?? const {},
        forecast?.reserveHealing ?? 0,
        reserveHealers,
      );
    }).toList();
    final best = candidates.reduce(
      (a, b) => compareEstimates(a, b) <= 0 ? a : b,
    );
    return (
      best: best,
      evaluated: candidates.length,
      tied: candidates
          .where((candidate) => compareEstimates(best, candidate) == 0)
          .length,
    );
  }

  Iterable<List<Fighter>> permutations(List<Fighter> remaining) sync* {
    if (remaining.isEmpty) {
      yield [];
      return;
    }
    for (var i = 0; i < remaining.length; i++) {
      for (final tail in permutations([...remaining]..removeAt(i))) {
        yield [remaining[i], ...tail];
      }
    }
  }

  PlacementEstimate estimateOrder(
    List<Fighter> order, {
    required Map<String, double> attacks,
    required Map<String, double> transformed,
    required List<Synergy> synergies,
    double? enemyHp,
    Raid raid = const Raid(),
    Map<String, Map<Ability, double>> thresholdUptimes = const {},
    double reserveHealing = 0,
    Set<String> reserveHealers = const {},
  }) => _estimate(
    order,
    attacks,
    transformed,
    activeSynergies(order, synergies),
    enemyHp,
    raid,
    thresholdUptimes,
    reserveHealing,
    reserveHealers,
  );

  double passiveAttackPower(
    Fighter fighter,
    List<Fighter> living,
    List<Synergy> synergies,
    Raid raid,
  ) => attackBonus(fighter.attack, [
    for (final rule in synergies)
      if (rule.everyone || isWorld(fighter, rule))
        (rule.attack, raid.multiplicative),
    for (final source in living)
      for (final ability in source.abilities)
        if (!ability.transformed &&
            ability.hasRequiredAlly(source, living) &&
            (source == living.first
                ? ability.trigger == Trigger.active ||
                      ability.trigger == Trigger.alive
                : raid.reserveSupport &&
                      ability.trigger == Trigger.alive &&
                      ability.presence == Presence.team))
          for (final effect in ability.effects)
            if (effect.kind == Kind.attack &&
                (effect.target == Target.allies ||
                    (effect.target == Target.self && source == fighter)))
              (
                effect.value * ability.chance * effect.chance,
                effect.multiplicative ?? raid.multiplicative,
              ),
  ]);

  Map<String, double> damagePerAction(
    List<Fighter> order, {
    required Map<String, double> transformed,
    required List<Synergy> synergies,
    required Raid raid,
    double? enemyHp,
  }) {
    final originalOrder = order;
    order = [
      for (final fighter in order)
        fighter.withCopiedOpponentAbility(raid.abilities),
    ];
    final auras = order
        .map((fighter) => _auras(fighter, multiplicative: raid.multiplicative))
        .toList();
    final reserveAuras = originalOrder
        .map((fighter) => _auras(fighter, multiplicative: raid.multiplicative))
        .toList();
    final active = activeSynergies(order, synergies);
    return {
      for (final (index, fighter) in order.indexed)
        fighter.id: _damagePerAction(
          fighter,
          (transformed[fighter.id] ?? 0).clamp(0.0, 1.0),
          order.skip(index),
          _teamBuffs(order, index, active, [
            for (var owner = 0; owner < order.length; owner++)
              owner == index ? auras[owner] : reserveAuras[owner],
          ], raid),
          raid,
          enemyHp,
          max(1, raid.enemies - index),
          index,
        ),
    };
  }

  double _damagePerAction(
    Fighter fighter,
    double transformedShare,
    Iterable<Fighter> living,
    List<(double, bool)> teamBuffs,
    Raid raid,
    double? enemyHp,
    int targets,
    int lostAllies,
  ) {
    double damage(bool transformed) {
      final profile = _personal(
        fighter,
        1,
        transformed,
        living,
        raid,
        lostAllies: lostAllies,
      );
      final direct = _damage(fighter, profile, teamBuffs, raid.defense);
      if (enemyHp == null) return direct;
      final areaBase = raid.areaCrit
          ? direct
          : _damage(fighter, profile, teamBuffs, raid.defense, critical: false);
      final area =
          areaBase *
          _areaMultiplier(
            fighter,
            targets,
            transformed,
            maxRatio: areaBase > 0 ? enemyHp / areaBase : 0,
          );
      return min(enemyHp * targets, min(direct, enemyHp) + area);
    }

    return damage(false) * (1 - transformedShare) +
        damage(true) * transformedShare;
  }

  List<(double, bool)> _teamBuffs(
    List<Fighter> order,
    int index,
    List<Synergy> synergies,
    List<List<(Ability, (double, bool))>> auras,
    Raid raid,
  ) => [
    for (final rule in synergies)
      if (rule.everyone || isWorld(order[index], rule))
        (rule.attack, raid.multiplicative),
    for (final (owner, effects) in auras.indexed)
      if (owner == index || (raid.reserveSupport && owner > index))
        for (final (ability, effect) in effects)
          if (ability.hasRequiredAlly(order[owner], order.skip(index))) effect,
  ];

  double _damage(
    Fighter fighter,
    _AttackProfile profile,
    List<(double, bool)> teamBuffs,
    double defense, {
    bool critical = true,
  }) => CombatRules.expectedActionDamage(
    attackBonus(fighter.attack, [...profile.buffs, ...teamBuffs]),
    defense,
    profile.patterns,
    critical ? profile.criticals : const [],
  );

  PlacementEstimate _estimate(
    List<Fighter> order,
    Map<String, double> attacks,
    Map<String, double> transformed,
    List<Synergy> synergies,
    double? enemyHp,
    Raid raid,
    Map<String, Map<Ability, double>> thresholdUptimes,
    double reserveHealing,
    Set<String> reserveHealers,
  ) {
    final originalOrder = order;
    order = [
      for (final fighter in order)
        fighter.withCopiedOpponentAbility(raid.abilities),
    ];
    final auras = order
        .map((fighter) => _auras(fighter, multiplicative: raid.multiplicative))
        .toList();
    final reserveAuras = originalOrder
        .map((fighter) => _auras(fighter, multiplicative: raid.multiplicative))
        .toList();
    var base = 0.0, personal = 0.0, area = 0.0, collective = 0.0;
    // Each healer placed earlier loses the chance to heal this ally.
    var healersPassed = 0, missedReserveHeals = 0;
    for (final (index, fighter) in order.indexed) {
      if (reserveHealers.contains(fighter.id)) {
        healersPassed++;
      } else {
        missedReserveHeals += healersPassed;
      }
      final count = max(0.0, attacks[fighter.id] ?? 0);
      if (count == 0) continue;
      final fraction = (transformed[fighter.id] ?? 0).clamp(0.0, 1.0);
      final living = order.skip(index);
      final teamBuffs = _teamBuffs(order, index, synergies, [
        for (var owner = 0; owner < order.length; owner++)
          owner == index ? auras[owner] : reserveAuras[owner],
      ], raid);
      final uptimes = thresholdUptimes[fighter.id] ?? const <Ability, double>{};
      final before = _personal(
        fighter,
        count * (1 - fraction),
        false,
        living,
        raid,
        thresholdUptimes: uptimes,
        lostAllies: index,
      );
      final after = _personal(
        fighter,
        count * fraction,
        true,
        living,
        raid,
        thresholdUptimes: uptimes,
        lostAllies: index,
      );
      final beforeCount = count * (1 - fraction), afterCount = count * fraction;
      final ownDamage =
          _damage(fighter, before, const [], raid.defense) * beforeCount +
          _damage(fighter, after, const [], raid.defense) * afterCount;
      final beforeDamage =
          _damage(fighter, before, teamBuffs, raid.defense) * beforeCount;
      final afterDamage =
          _damage(fighter, after, teamBuffs, raid.defense) * afterCount;
      final targets = max(1, raid.enemies - index);
      final beforeArea = raid.areaCrit
          ? beforeDamage
          : _damage(fighter, before, teamBuffs, raid.defense, critical: false) *
                beforeCount;
      final afterArea = raid.areaCrit
          ? afterDamage
          : _damage(fighter, after, teamBuffs, raid.defense, critical: false) *
                afterCount;
      area +=
          beforeArea * _areaMultiplier(fighter, targets, false) +
          afterArea * _areaMultiplier(fighter, targets, true);
      final baseDamage =
          CombatRules.hitDamage(fighter.attack, defense: raid.defense) * count;
      base += baseDamage;
      personal += ownDamage - baseDamage;
      if (enemyHp != null) {
        personal += _burnDamage(
          fighter,
          count,
          fraction,
          targets,
          enemyHp,
          raid.burnStacks,
          living,
        );
      }
      collective += beforeDamage + afterDamage - ownDamage;
    }
    return PlacementEstimate(
      order,
      base,
      personal,
      area,
      collective,
      reserveHealing: reserveHealing,
      missedReserveHeals: missedReserveHeals,
    );
  }

  double _burnDamage(
    Fighter fighter,
    double attacks,
    double transformedShare,
    int enemies,
    double enemyHp,
    bool burnStacks,
    Iterable<Fighter> living,
  ) {
    var damage = 0.0;
    for (final ability in fighter.abilities) {
      if ((ability.trigger != Trigger.before &&
              ability.trigger != Trigger.after) ||
          !ability.hasRequiredAlly(fighter, living)) {
        continue;
      }
      final actions = ability.transformed
          ? attacks * transformedShare
          : attacks;
      for (final effect in ability.effects) {
        if (effect.kind != Kind.burn || effect.turns <= 0) continue;
        final targets = switch (effect.target) {
          Target.enemy => 1,
          Target.enemies => enemies,
          Target.others => enemies - 1,
          _ => 0,
        };
        final probability = (ability.chance * effect.chance).clamp(0.0, 1.0);
        final phase = ability.transformed ? 1.0 : transformedShare;
        final proc = CombatRules.actionProcs(
          fighter.abilities,
          ability.trigger,
          probability,
          transformedShare: phase,
        );
        if (!burnStacks) {
          final patterns = ability.limit > 0
              ? CombatRules.fighterStrikePatterns(
                  fighter.abilities,
                  transformedShare: phase,
                ).toList()
              : const <StrikePattern>[];
          damage +=
              CombatRules.refreshedEffectTurns(
                actions,
                effect.turns,
                proc.chance,
                limit: ability.limit,
                chancePerStrike: probability,
                patterns: patterns,
              ) *
              effect.value *
              enemyHp *
              targets;
          continue;
        }
        final availableActions = ability.limit > 0
            ? min(actions, ability.limit / max(1e-9, proc.count))
            : actions;
        double activeBurns(int attempts) =>
            min(effect.stacks.toDouble(), proc.count * attempts);
        final rampTurns = min(availableActions.floor(), effect.turns - 1);
        var ticks =
            (availableActions - rampTurns) *
            activeBurns(min(rampTurns + 1, effect.turns));
        for (var turn = 1; turn <= rampTurns; turn++) {
          ticks += activeBurns(turn);
        }
        damage += ticks * effect.value * enemyHp * targets;
      }
    }
    return damage;
  }

  double _areaMultiplier(
    Fighter fighter,
    int enemies,
    bool transformed, {
    double maxRatio = double.infinity,
  }) {
    const attackTriggers = {
      Trigger.before,
      Trigger.after,
      Trigger.alive,
      Trigger.active,
    };
    var multiplier = 0.0;
    for (final ability in fighter.abilities) {
      if (!attackTriggers.contains(ability.trigger) ||
          (ability.transformed && !transformed)) {
        continue;
      }
      for (final effect in ability.effects.where(
        (effect) => effect.kind == Kind.area || effect.kind == Kind.pierce,
      )) {
        final targets = effect.kind == Kind.pierce
            ? (enemies > 1 ? 1 : 0)
            : switch (effect.target) {
                Target.others => enemies - 1,
                Target.enemies => enemies,
                Target.enemy => 1,
                _ => 0,
              };
        multiplier +=
            targets *
            min(effect.value, maxRatio) *
            ability.chance *
            effect.chance;
      }
    }
    return multiplier;
  }

  List<(Ability, (double, bool))> _auras(
    Fighter fighter, {
    bool multiplicative = false,
  }) => [
    for (final ability in fighter.abilities)
      if (ability.trigger == Trigger.alive &&
          ability.presence == Presence.team &&
          !ability.transformed)
        for (final effect in ability.effects)
          if (effect.kind == Kind.attack &&
              effect.target == Target.allies &&
              effect.turns == 0)
            (
              ability,
              (
                effect.value * ability.chance * effect.chance,
                effect.multiplicative ?? multiplicative,
              ),
            ),
  ];

  _AttackProfile _personal(
    Fighter fighter,
    double attacks,
    bool transformed,
    Iterable<Fighter> living,
    Raid raid, {
    Map<Ability, double> thresholdUptimes = const {},
    int lostAllies = 0,
  }) {
    final buffs = <(double, bool)>[];
    final criticals = <CriticalRoll>[];
    final multiHits = <StrikePattern>[];
    for (final ability in fighter.abilities) {
      if (!personalTriggers.contains(ability.trigger) ||
          !ability.hasRequiredAlly(fighter, living) ||
          ((ability.trigger == Trigger.threshold || ability.transformed) &&
              !transformed)) {
        continue;
      }
      for (final effect in ability.effects) {
        if (effect.target != Target.self &&
            !(effect.target == Target.allies &&
                {Trigger.alive, Trigger.active}.contains(ability.trigger) &&
                ability.presence == Presence.field)) {
          continue;
        }
        final chance = (ability.chance * effect.chance).clamp(0.0, 1.0);
        switch (effect.kind) {
          case Kind.rage:
            buffs.add((
              effect.value * min(lostAllies, effect.stacks) * chance,
              effect.multiplicative ?? raid.multiplicative,
            ));
          case Kind.critical:
            criticals.add((multiplier: max(1.0, effect.value), chance: chance));
          case Kind.multiHit when ability.trigger == Trigger.before:
            multiHits.add((
              strikes: effect.stacks,
              strength: effect.value,
              chance: chance,
            ));
          case Kind.attack:
            final uptime =
                ability.trigger == Trigger.lowHealth ||
                    ability.trigger == Trigger.evolution
                ? thresholdUptimes[ability] ?? ability.threshold
                : effect.turns > 0 && attacks > 0
                ? min(1.0, effect.turns / attacks)
                : 1.0;
            buffs.add((
              effect.value * chance * uptime,
              effect.multiplicative ?? raid.multiplicative,
            ));
          case Kind.attackOnce:
            final active = max(0.0, attacks - effect.stacks + 1);
            final uptime = attacks <= 0
                ? 0.0
                : (effect.turns == 0
                          ? active
                          : min(active, effect.turns.toDouble())) /
                      attacks;
            buffs.add((
              effect.value * chance * uptime,
              effect.multiplicative ?? raid.multiplicative,
            ));
          case Kind.growth when ability.trigger == Trigger.turn:
            final averageStacks = min(
              effect.stacks.toDouble(),
              max(0.0, (attacks + 1) / 2),
            );
            buffs.add((
              effect.value * chance * averageStacks,
              effect.multiplicative ?? raid.multiplicative,
            ));
          default:
            break;
        }
      }
    }
    return (
      buffs: buffs,
      criticals: criticals,
      patterns: CombatRules.strikePatterns(multiHits).toList(),
    );
  }
}
