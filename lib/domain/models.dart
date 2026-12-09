import 'dart:math';

typedef Json = Map<String, dynamic>;
typedef StrikePattern = ({int strikes, double strength, double chance});
typedef CriticalRoll = ({double multiplier, double chance});

class CombatRules {
  static const attackShare = .30;
  static const enemyAttackMultiplier = 1.05;

  // Expected share of target actions during which a recurring silence is active.
  static double silenceCoverage(
    List<Ability> abilities,
    double actions, {
    bool targetActsFirst = false,
  }) {
    if (actions <= 0) return 0;
    var unsilenced = 1.0;
    for (final ability in abilities) {
      for (final effect in ability.effects) {
        if (effect.kind != Kind.silence ||
            effect.turns <= 0 ||
            !{Target.enemy, Target.enemies}.contains(effect.target)) {
          continue;
        }
        final chance = (ability.chance * effect.chance).clamp(0.0, 1.0);
        final recurring = {
          Trigger.before,
          Trigger.after,
          Trigger.turn,
          Trigger.hit,
        }.contains(ability.trigger);
        final delayed =
            targetActsFirst &&
            {
              Trigger.before,
              Trigger.after,
              Trigger.hit,
            }.contains(ability.trigger);
        final available = max(0.0, actions - (delayed ? 1 : 0));
        final ticks = recurring
            ? refreshedEffectTurns(
                available,
                effect.turns,
                chance,
                limit: ability.limit,
                chancePerStrike: chance,
                patterns: fighterStrikePatterns(abilities).toList(),
              )
            : min(available, effect.turns.toDouble()) * chance;
        unsilenced *= 1 - (ticks / actions).clamp(0.0, 1.0);
      }
    }
    return 1 - unsilenced;
  }

  static double hitDamage(
    double attack, {
    double multiplier = 1,
    double defense = 0,
  }) => max(0.0, attack * attackShare * multiplier - defense);

  static Iterable<StrikePattern> strikePatterns(
    Iterable<StrikePattern> alternatives,
  ) sync* {
    var remaining = 1.0;
    for (final option in alternatives) {
      final chance = option.chance.clamp(0.0, 1.0);
      if (chance == 0) continue;
      yield (
        strikes: max(1, option.strikes),
        strength: option.strength,
        chance: remaining * chance,
      );
      remaining *= 1 - chance;
      if (remaining == 0) return;
    }
    yield (strikes: 1, strength: 1, chance: remaining);
  }

  static double expectedActionDamage(
    double attack,
    double defense,
    Iterable<StrikePattern> patterns,
    List<CriticalRoll> criticals,
  ) {
    // Once a hit gets through defense, later critical rolls are linear.
    final expectedMultipliers = List<double>.filled(criticals.length + 1, 1);
    for (var index = criticals.length - 1; index >= 0; index--) {
      final roll = criticals[index];
      expectedMultipliers[index] =
          expectedMultipliers[index + 1] *
          (1 + roll.chance * (roll.multiplier - 1));
    }
    double expectedHit(double damage, int index) {
      if (damage >= defense) {
        return damage * expectedMultipliers[index] - defense;
      }
      if (damage <= 0 || index == criticals.length) return 0;
      final roll = criticals[index];
      return (1 - roll.chance) * expectedHit(damage, index + 1) +
          roll.chance * expectedHit(damage * roll.multiplier, index + 1);
    }

    return patterns.fold(
      0.0,
      (total, option) =>
          total +
          option.chance *
              option.strikes *
              expectedHit(hitDamage(attack, multiplier: option.strength), 0),
    );
  }

  static double refreshedEffectTurns(
    double actions,
    int duration,
    double chancePerAction, {
    int limit = 0,
    double chancePerStrike = 0,
    List<StrikePattern> patterns = const [],
  }) {
    if (actions <= 0 || duration <= 0 || chancePerAction <= 0) return 0;
    if (limit > 0 &&
        patterns.isNotEmpty &&
        limit <
            patterns.map((pattern) => pattern.strikes).reduce(max) *
                actions.ceil()) {
      return _limitedRefreshTurns(
        actions,
        duration,
        limit,
        chancePerStrike,
        chancePerAction,
        patterns,
      );
    }
    double active(int attempts) =>
        1 - pow(1 - chancePerAction, attempts).toDouble();
    final rampTurns = min(actions.floor(), duration - 1);
    var ticks = (actions - rampTurns) * active(rampTurns + 1);
    for (var turn = 1; turn <= rampTurns; turn++) {
      ticks += active(turn);
    }
    return ticks;
  }

  static double _limitedRefreshTurns(
    double actions,
    int duration,
    int limit,
    double chancePerStrike,
    double chancePerAction,
    Iterable<StrikePattern> patterns,
  ) {
    if (actions <= 0 || chancePerAction <= 0) return 0;
    final successes = List<double>.filled(limit, 0);
    for (final pattern in patterns) {
      final branch = List<double>.filled(limit, 0);
      branch[0] = pattern.chance;
      for (var strike = 0; strike < pattern.strikes; strike++) {
        for (var count = limit - 1; count > 0; count--) {
          branch[count] =
              branch[count] * (1 - chancePerStrike) +
              branch[count - 1] * chancePerStrike;
        }
        branch[0] *= 1 - chancePerStrike;
      }
      for (var count = 0; count < limit; count++) {
        successes[count] += branch[count];
      }
    }

    var prior = List<double>.filled(limit, 0)..[0] = 1;
    var ticks = 0.0;
    for (var turn = 1; turn <= actions.ceil(); turn++) {
      if (turn > duration) {
        final next = List<double>.filled(limit, 0);
        for (var count = 0; count < limit; count++) {
          if (prior[count] == 0) continue;
          for (var added = 0; count + added < limit; added++) {
            next[count + added] += prior[count] * successes[added];
          }
        }
        prior = next;
      }
      // A refresh needs a proc inside the active window and a remaining
      // activation at the start of that window.
      final available = prior.fold(0.0, (total, value) => total + value);
      if (available < 1e-10) break;
      ticks +=
          min(1, actions - turn + 1) *
          available *
          (1 - pow(1 - chancePerAction, min(turn, duration)));
    }
    return ticks;
  }

  // Multi-hit actions roll attack-triggered effects independently per strike.
  static ({double chance, double count}) actionProcs(
    List<Ability> abilities,
    Trigger trigger,
    double probability, {
    double transformedShare = 0,
  }) {
    if (trigger != Trigger.before && trigger != Trigger.after) {
      return (chance: probability, count: probability);
    }
    var chance = 0.0, count = 0.0;
    for (final pattern in fighterStrikePatterns(
      abilities,
      transformedShare: transformedShare,
    )) {
      chance += pattern.chance * (1 - pow(1 - probability, pattern.strikes));
      count += pattern.chance * pattern.strikes * probability;
    }
    return (chance: chance, count: count);
  }

  static Iterable<StrikePattern> fighterStrikePatterns(
    List<Ability> abilities, {
    double transformedShare = 0,
  }) => strikePatterns([
    for (final ability in abilities)
      if (ability.trigger == Trigger.before)
        for (final effect in ability.effects)
          if (effect.kind == Kind.multiHit)
            (
              strikes: effect.stacks,
              strength: effect.value,
              chance:
                  ability.chance *
                  effect.chance *
                  (ability.transformed ? transformedShare : 1),
            ),
  ]);
}

enum Trigger {
  combat('Début du combat'),
  entry('Entrée en combat'),
  turn('Début du tour'),
  end('Fin du tour'),
  before('Avant une attaque'),
  after('Après une attaque'),
  hit('Attaque reçue'),
  kill('Élimination'),
  threshold('Seuil de PV'),
  evolution('Évolution au seuil de PV'),
  lowHealth('Aura sous un seuil de PV'),
  death('Mort'),
  alive('Aura en vie'),
  active('Aura au combat');

  const Trigger(this.label);
  final String label;
  bool get atHealthThreshold => this == threshold || this == evolution;
}

enum Kind {
  critical('Critique'),
  dodge('Esquive'),
  resist('Résistance'),
  reflect('Renvoi de dégâts'),
  area('Zone'),
  pierce('Percée'),
  burn('Brûlure'),
  poison('Poison'),
  freeze('Gel'),
  stun('Étourdissement'),
  silence('Silence'),
  strongHit('Frappe renforcée'),
  controlResist('Résistance au gel et à l’étourdissement'),
  multiHit('Coups multiples'),
  heal('Soin'),
  lifeSteal('Vol de vie'),
  initiative('Initiative'),
  copyOpponent('Copie de la capacité adverse'),
  rage('Rage à la perte d’un allié'),
  teamGuardAfterLoss('Protection d’équipe après la perte d’un allié'),
  shield('Bouclier'),
  revive('Résurrection'),
  transform('Transformation'),
  attack('Bonus d’ATK'),
  attackOnce('Boost d’attaque une fois'),
  attackDown('Réduction d’ATK'),
  growth('ATK progressive'),
  counter('Contre-attaque'),
  cleanse('Purification');

  const Kind(this.label);
  final String label;
  bool get skipsTurn => this == freeze || this == stun;
}

enum Target {
  self('Lanceur'),
  ally('Autre allié'),
  allies('Tous les alliés'),
  injured('Allié le plus blessé'),
  enemy('Adversaire actif'),
  enemies('Tous les adversaires'),
  others('Adversaires secondaires');

  const Target(this.label);
  final String label;
}

enum Basis {
  fixed('Valeur fixe'),
  attack('ATK du lanceur'),
  health('PV max de la cible'),
  targetAttack('ATK de la cible'),
  sourceHealth('PV max du lanceur');

  const Basis(this.label);
  final String label;
}

enum StackRule {
  refresh('Renouveler'),
  stack('Cumuler'),
  ignore('Ignorer');

  const StackRule(this.label);
  final String label;
}

enum Presence {
  field('Sur le terrain'),
  team('Dans l’équipe');

  const Presence(this.label);
  final String label;
}

class Effect {
  const Effect(
    this.kind, {
    this.target = Target.self,
    this.value = 0,
    this.chance = 1,
    this.turns = 0,
    this.basis = Basis.fixed,
    this.stacks = 1,
    this.rule = StackRule.refresh,
    this.persistent = false,
    this.multiplicative,
    this.cleanses = const {Kind.burn, Kind.poison, Kind.freeze},
    this.attackReduction = 0,
  });
  final Kind kind;
  final Target target;
  final double value, chance, attackReduction;
  final int turns, stacks;
  final Basis basis;
  final StackRule rule;
  final bool persistent;
  final bool? multiplicative;
  final Set<Kind> cleanses;

  double get attackPenalty => switch (kind) {
    Kind.attackDown => value.clamp(0.0, 1.0),
    Kind.burn => attackReduction.clamp(0.0, 1.0),
    _ => 0.0,
  };

  String get description {
    final amount = switch (kind) {
      Kind.critical || Kind.counter => ' ×${value.toStringAsFixed(2)}',
      Kind.freeze ||
      Kind.stun ||
      Kind.cleanse ||
      Kind.dodge ||
      Kind.transform => '',
      Kind.initiative => ' · Frappe toujours en premier',
      Kind.copyOpponent => ' · Copie une capacité à l’entrée',
      Kind.attackOnce =>
        ' · +${_formatAttackReduction(value)} % dès le tour $stacks en première ligne',
      Kind.multiHit =>
        ' · $stacks coups à ${_formatAttackReduction(value)} % de l’ATK',
      Kind.heal ||
      Kind.shield ||
      Kind.poison when basis == Basis.fixed => ' ${value.toStringAsFixed(1)}',
      Kind.heal ||
      Kind.shield => ' ${_formatAttackReduction(value)} % (${basis.label})',
      Kind.lifeSteal =>
        ' ${_formatAttackReduction(value)} % des dégâts infligés',
      Kind.reflect => ' ${_formatAttackReduction(value)} % des dégâts reçus',
      Kind.attackDown ||
      Kind.controlResist => ' ${_formatAttackReduction(value)} %',
      _ => ' ${(100 * value).toStringAsFixed(0)} %',
    };
    final duration = turns > 0 ? ' · $turns t.' : '';
    final probability = chance < 1
        ? ' · ${(chance * 100).round()} % de chances'
        : '';
    final removed = kind == Kind.cleanse
        ? ' (${cleanses.map((kind) => kind.label).join(', ')})'
        : '';
    final reduction = kind == Kind.burn && attackReduction > 0
        ? ' · ATK −${_formatAttackReduction(attackReduction)} %'
        : '';
    return '${kind.label}$removed$amount · ${target.label}$duration$probability$reduction';
  }

  Json toJson() => {
    'kind': kind.name,
    'target': target.name,
    'value': value,
    'chance': chance,
    'turns': turns,
    'basis': basis.name,
    'stacks': stacks,
    'rule': rule.name,
    'persistent': persistent,
    'multiplicative': multiplicative,
    'cleanses': cleanses.map((kind) => kind.name).toList(),
    if (attackReduction != 0) 'attackReduction': attackReduction,
  };
  factory Effect.fromJson(Json j) => Effect(
    Kind.values.byName(j['kind']),
    target: Target.values.byName(j['target']),
    value: number(j, 'value', 0),
    chance: number(j, 'chance', 1),
    turns: integer(j, 'turns', 0),
    basis: Basis.values.byName(j['basis']),
    stacks: integer(j, 'stacks', 1),
    rule: StackRule.values.byName(j['rule']),
    persistent: j['persistent'] == true,
    multiplicative: j['multiplicative'],
    attackReduction: number(j, 'attackReduction', 0),
    cleanses:
        (j['cleanses'] as List?)
            ?.map((name) => Kind.values.byName(name))
            .toSet() ??
        const {Kind.burn, Kind.poison, Kind.freeze},
  );
}

String _formatAttackReduction(double value) => (value * 100)
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'\.?0+$'), '')
    .replaceAll('.', ',');

class Ability {
  const Ability(
    this.name,
    this.trigger,
    this.effects, {
    this.chance = 1,
    this.limit = 0,
    this.threshold = .35,
    this.presence = Presence.field,
    this.transformed = false,
    this.requiresWorldAlly = false,
    this.catalogId,
    this.catalogValues = const {},
  });
  final String name;
  final Trigger trigger;
  final List<Effect> effects;
  final double chance, threshold;
  final int limit;
  final Presence presence;
  final bool transformed, requiresWorldAlly;
  final String? catalogId;
  final Map<String, double> catalogValues;

  Ability normalizedCatalog() {
    if (catalogId != 'healAlly' && catalogId != 'healTeam') return this;
    return Ability(
      name,
      trigger,
      [
        for (final effect in effects)
          if (effect.kind == Kind.heal)
            Effect.fromJson({
              ...effect.toJson(),
              'chance': 1.0,
              if (catalogId == 'healTeam') 'basis': Basis.health.name,
            })
          else
            effect,
      ],
      chance: 1,
      limit: limit,
      threshold: threshold,
      presence: presence,
      transformed: transformed,
      requiresWorldAlly: requiresWorldAlly,
      catalogId: catalogId,
      catalogValues: {...catalogValues}..remove('chance'),
    );
  }

  bool hasRequiredAlly(Fighter source, Iterable<Fighter> living) =>
      !requiresWorldAlly ||
      living.any((ally) => ally.id != source.id && ally.isFrom(source.world));

  bool healsFromReserve(Effect effect) =>
      trigger == Trigger.turn &&
      effect.kind == Kind.heal &&
      (effect.target == Target.ally ||
          effect.target == Target.allies ||
          effect.target == Target.injured);

  String get description {
    if (effects.isEmpty) return 'Effets à renseigner';
    final condition = trigger.atHealthThreshold || trigger == Trigger.lowHealth
        ? ' · sous ${(threshold * 100).round()} % des PV'
        : '';
    final probability = chance < 1
        ? ' · ${(chance * 100).round()} % de chances'
        : '';
    final max = limit > 0 ? ' · $limit activation(s)' : '';
    final state = transformed ? ' · après transformation' : '';
    final ally = requiresWorldAlly
        ? ' · avec un allié vivant du même univers'
        : '';
    final activationPresence = effects.every(healsFromReserve)
        ? Presence.team
        : presence;
    return '${trigger.label}$condition$probability$max$state$ally · ${activationPresence.label}\n${effects.map((e) => e.description).join('\n')}';
  }

  Json toJson() => {
    'name': name,
    'trigger': trigger.name,
    'effects': effects.map((e) => e.toJson()).toList(),
    'chance': chance,
    'limit': limit,
    'threshold': threshold,
    'presence': presence.name,
    'transformed': transformed,
    if (requiresWorldAlly) 'requiresWorldAlly': true,
    'catalogId': ?catalogId,
    if (catalogValues.isNotEmpty) 'catalogValues': catalogValues,
  };
  factory Ability.fromJson(Json j) => Ability(
    j['name'],
    Trigger.values.byName(j['trigger']),
    decodeList(j['effects'], Effect.fromJson),
    chance: number(j, 'chance', 1),
    limit: integer(j, 'limit', 0),
    threshold: number(j, 'threshold', .35),
    presence: Presence.values.byName(j['presence']),
    transformed: j['transformed'] == true,
    requiresWorldAlly: j['requiresWorldAlly'] == true,
    catalogId: j['catalogId'],
    catalogValues: numbers(j['catalogValues']),
  ).normalizedCatalog();
}

class LoadoutBonus {
  const LoadoutBonus(
    this.id,
    this.name,
    this.abilities, {
    this.world = '',
    this.rarity = '',
    bool owned = false,
    int? quantity,
    this.attackModifier = 0,
    this.hpModifier = 0,
    this.worldAttack = 0,
    this.locationBonusWorld = '',
    this.locationBonusAttack = 0,
    this.locationBonusHp = 0,
  }) : quantity = quantity ?? (owned ? 1 : 0);

  final String id, name, world, rarity;
  final List<Ability> abilities;
  final int quantity;
  bool get owned => quantity > 0;
  final double attackModifier, hpModifier, worldAttack;
  final String locationBonusWorld;
  final double locationBonusAttack, locationBonusHp;

  LoadoutBonus copy({
    String? name,
    List<Ability>? abilities,
    bool? owned,
    int? quantity,
    double? attackModifier,
    double? hpModifier,
    String? world,
    double? worldAttack,
    String? locationBonusWorld,
    double? locationBonusAttack,
    double? locationBonusHp,
  }) => LoadoutBonus(
    id,
    name ?? this.name,
    abilities ?? this.abilities,
    world: world ?? this.world,
    rarity: rarity,
    quantity:
        quantity ??
        (owned == null
            ? this.quantity
            : (owned ? (this.quantity > 0 ? this.quantity : 1) : 0)),
    attackModifier: attackModifier ?? this.attackModifier,
    hpModifier: hpModifier ?? this.hpModifier,
    worldAttack: worldAttack ?? this.worldAttack,
    locationBonusWorld: locationBonusWorld ?? this.locationBonusWorld,
    locationBonusAttack: locationBonusAttack ?? this.locationBonusAttack,
    locationBonusHp: locationBonusHp ?? this.locationBonusHp,
  );

  Fighter applyTo(Fighter fighter) => fighter.withLoadout(
    attackModifier:
        attackModifier +
        (locationBonusWorld.trim().isNotEmpty &&
                fighter.isFrom(locationBonusWorld)
            ? locationBonusAttack
            : 0),
    hpModifier:
        hpModifier +
        (locationBonusWorld.trim().isNotEmpty &&
                fighter.isFrom(locationBonusWorld)
            ? locationBonusHp
            : 0),
    abilities: [
      ...abilities,
      if (world.trim().isNotEmpty && worldAttack != 0 && fighter.isFrom(world))
        Ability('Bonus $world', Trigger.active, [
          Effect(Kind.attack, value: worldAttack),
        ]),
    ],
  );

  Json toJson() => {
    'id': id,
    'name': name,
    'abilities': abilities.map((ability) => ability.toJson()).toList(),
    if (world.isNotEmpty) 'world': world,
    if (rarity.isNotEmpty) 'rarity': rarity,
    'owned': owned,
    'quantity': quantity,
    if (attackModifier != 0) 'attackModifier': attackModifier,
    if (hpModifier != 0) 'hpModifier': hpModifier,
    if (worldAttack != 0) 'worldAttack': worldAttack,
    if (locationBonusWorld.isNotEmpty) 'locationBonusWorld': locationBonusWorld,
    if (locationBonusAttack != 0) 'locationBonusAttack': locationBonusAttack,
    if (locationBonusHp != 0) 'locationBonusHp': locationBonusHp,
  };

  factory LoadoutBonus.fromJson(Json json) => LoadoutBonus(
    json['id'],
    json['name'],
    decodeList(json['abilities'], Ability.fromJson),
    world: json['world'] ?? '',
    rarity: json['rarity'] ?? '',
    quantity: json['quantity'] is int && (json['quantity'] as int) >= 0
        ? json['quantity'] as int
        : (json['owned'] == true ? 1 : 0),
    attackModifier: number(json, 'attackModifier', 0),
    hpModifier: number(json, 'hpModifier', 0),
    worldAttack: number(json, 'worldAttack', 0),
    locationBonusWorld: json['locationBonusWorld'] ?? '',
    locationBonusAttack: number(json, 'locationBonusAttack', 0),
    locationBonusHp: number(json, 'locationBonusHp', 0),
  );
}

enum EvolutionStage {
  none('Aucune', 0),
  awakening('Éveil', .10),
  radiance('Éclat', .20),
  ascension('Ascension', .30);

  const EvolutionStage(this.label, this.bonus);
  final String label;
  final double bonus;
}

enum EngravingType {
  none('Aucune'),
  attack('ATK'),
  hp('PV'),
  ability('Capacité');

  const EngravingType(this.label);
  final String label;
}

// Values are percentages; the middle values for SS and SSS use the midpoint.
const engravingGrades = <String, double>{
  'F-': .8,
  'F': 1,
  'F+': 1.2,
  'D-': 1.35,
  'D': 1.5,
  'D+': 1.65,
  'C-': 1.85,
  'C': 2,
  'C+': 2.15,
  'B-': 2.35,
  'B': 2.5,
  'B+': 2.65,
  'A-': 2.85,
  'A': 3,
  'A+': 3.15,
  'S-': 3.35,
  'S': 3.5,
  'S+': 3.65,
  'SS-': 3.85,
  'SS': 4.075,
  'SS+': 4.3,
  'SSS-': 4.6,
  'SSS': 4.8,
  'SSS+': 5,
};

class Fighter {
  const Fighter(
    this.id,
    this.name,
    this.world,
    this.attack, {
    this.hp,
    this.defense = 0,
    this.rarity = '',
    this.art = '',
    this.owned = false,
    this.abilities = const [],
    this.averages = const {},
    this.positions = const {},
    this.engravingType = EngravingType.none,
    this.engravingGrade,
    this.engravingAbility = 0,
    this.engravingAttack = 0,
    this.engravingHp = 0,
    this.engravingApplied = false,
    this.evolution = EvolutionStage.none,
    this.evolutionApplied = false,
  });
  final EngravingType engravingType;
  final String? engravingGrade;
  final double engravingAbility, engravingAttack, engravingHp;
  double get engravingRate => (engravingGrades[engravingGrade] ?? 0) / 100;
  double get engravingAttackRate => switch (engravingType) {
    EngravingType.attack => engravingRate,
    EngravingType.hp => -engravingRate,
    EngravingType.ability => -engravingRate / 2,
    EngravingType.none => 0,
  };
  double get engravingHpRate => switch (engravingType) {
    EngravingType.attack => -engravingRate,
    EngravingType.hp => engravingRate,
    EngravingType.ability => -engravingRate / 2,
    EngravingType.none => 0,
  };
  final bool engravingApplied, evolutionApplied;
  final EvolutionStage evolution;
  final String id, name, world, rarity, art;
  final double attack, defense;
  final bool owned;
  final double? hp;
  double get maxHp => hp ?? max(1.0, attack);
  bool isFrom(String world) =>
      this.world.trim().toLowerCase() == world.trim().toLowerCase();
  Fighter withCopiedOpponentAbility(List<Ability> opponentAbilities) {
    final copy = abilities
        .where(
          (ability) =>
              ability.trigger == Trigger.entry &&
              ability.effects.any((effect) => effect.kind == Kind.copyOpponent),
        )
        .firstOrNull;
    if (copy == null) return this;
    final copyEffect = copy.effects.firstWhere(
      (effect) => effect.kind == Kind.copyOpponent,
    );
    final copied = opponentAbilities
        .where(
          (ability) =>
              ability.effects.isNotEmpty &&
              ability.effects.every(
                (effect) => effect.kind != Kind.copyOpponent,
              ),
        )
        .firstOrNull;
    if (copied == null) return this;
    final weighted = Ability.fromJson({
      ...copied.toJson(),
      'chance': copied.chance * copy.chance * copyEffect.chance,
    });
    return withLoadout(abilities: [weighted]);
  }

  final List<Ability> abilities;
  final Map<String, double> averages;
  final Map<int, Map<String, double>> positions;
  String get role {
    final kinds = abilities.expand((a) => a.effects).map((e) => e.kind).toSet();
    return [
      if (kinds.contains(Kind.area)) 'DPS multicible' else 'DPS monocible',
      if (abilities
          .expand((ability) => ability.effects)
          .any(
            (effect) =>
                {
                  Kind.heal,
                  Kind.shield,
                  Kind.cleanse,
                  Kind.attack,
                }.contains(effect.kind) &&
                {
                  Target.ally,
                  Target.allies,
                  Target.injured,
                }.contains(effect.target),
          ))
        'Support',
      if (kinds.contains(Kind.freeze)) 'Contrôle',
      if (kinds.any({Kind.resist, Kind.revive, Kind.dodge}.contains))
        'Survivabilité',
    ].join(' · ');
  }

  Fighter withEvolution() {
    if (evolutionApplied || evolution == EvolutionStage.none) return this;
    final multiplier = 1 + evolution.bonus;
    return _copy(
      attack: attack * multiplier,
      hp: maxHp * multiplier,
      defense: defense * multiplier,
      evolutionApplied: true,
    );
  }

  Fighter withEngraving() {
    if (!evolutionApplied && evolution != EvolutionStage.none) {
      return withEvolution().withEngraving();
    }
    if (engravingApplied ||
        (engravingAbility == 0 &&
            engravingAttack == 0 &&
            engravingHp == 0 &&
            engravingRate == 0)) {
      return this;
    }
    final factor =
        1 +
        engravingAbility +
        (engravingType == EngravingType.ability ? engravingRate * 2 : 0);
    double chance(double value) =>
        value >= 1 ? value : (value * factor).clamp(0.0, 1.0);
    Effect boost(Effect e) {
      final hasPercentageValue =
          !{
            Kind.dodge,
            Kind.freeze,
            Kind.stun,
            Kind.cleanse,
            Kind.initiative,
            Kind.copyOpponent,
            Kind.transform,
          }.contains(e.kind) &&
          !({Kind.heal, Kind.shield, Kind.poison}.contains(e.kind) &&
              e.basis == Basis.fixed);
      return Effect(
        e.kind,
        target: e.target,
        value: hasPercentageValue ? e.value * factor : e.value,
        chance: chance(e.chance),
        turns: e.turns,
        basis: e.basis,
        stacks: e.stacks,
        rule: e.rule,
        persistent: e.persistent,
        multiplicative: e.multiplicative,
        cleanses: e.cleanses,
        attackReduction: e.attackReduction * factor,
      );
    }

    return _copy(
      attack: max(0, attack * (1 + engravingAttackRate) + engravingAttack),
      hp: max(1, maxHp * (1 + engravingHpRate) + engravingHp),
      abilities: [
        for (final a in abilities)
          Ability(
            a.name,
            a.trigger,
            [for (final e in a.effects) boost(e)],
            chance: chance(a.chance),
            limit: a.limit,
            threshold: a.threshold,
            presence: a.presence,
            transformed: a.transformed,
            requiresWorldAlly: a.requiresWorldAlly,
            catalogId: a.catalogId,
            catalogValues: a.catalogValues,
          ),
      ],
      engravingApplied: true,
    );
  }

  Fighter withId(String id, String name) =>
      _copy(id: id, name: name, owned: false);
  Fighter withOwnership(bool value) => _copy(owned: value);
  Fighter withArt(String value) => _copy(art: value);

  Fighter withLoadout({
    double attackModifier = 0,
    double hpModifier = 0,
    required List<Ability> abilities,
  }) => abilities.isEmpty && attackModifier == 0 && hpModifier == 0
      ? this
      : _copy(
          attack: max(0, attack * (1 + attackModifier)),
          hp: attackModifier == 0 && hpModifier == 0
              ? hp
              : max(1, maxHp * (1 + hpModifier)),
          abilities: [...this.abilities, ...abilities],
        );

  Fighter _copy({
    String? id,
    String? name,
    String? art,
    bool? owned,
    List<Ability>? abilities,
    double? attack,
    double? hp,
    double? defense,
    bool? engravingApplied,
    bool? evolutionApplied,
  }) => Fighter(
    id ?? this.id,
    name ?? this.name,
    world,
    attack ?? this.attack,
    hp: hp ?? this.hp,
    defense: defense ?? this.defense,
    rarity: rarity,
    art: art ?? this.art,
    owned: owned ?? this.owned,
    abilities: abilities ?? this.abilities,
    averages: averages,
    positions: positions,
    engravingType: engravingType,
    engravingGrade: engravingGrade,
    engravingAbility: engravingAbility,
    engravingAttack: engravingAttack,
    engravingHp: engravingHp,
    engravingApplied: engravingApplied ?? this.engravingApplied,
    evolution: evolution,
    evolutionApplied: evolutionApplied ?? this.evolutionApplied,
  );

  Json toJson() => {
    'id': id,
    'name': name,
    'world': world,
    'attack': attack,
    'hp': hp,
    'defense': defense,
    'rarity': rarity,
    'art': art,
    'owned': owned,
    'abilities': abilities.map((a) => a.toJson()).toList(),
    'averages': averages,
    'positions': positions.map((k, v) => MapEntry('$k', v)),
    if (evolution != EvolutionStage.none) 'evolution': evolution.name,
    if (engravingType != EngravingType.none)
      'engravingType': engravingType.name,
    if (engravingGrade != null) 'engravingGrade': engravingGrade,
    if (engravingAbility != 0) 'engravingAbility': engravingAbility,
    if (engravingAttack != 0) 'engravingAttack': engravingAttack,
    if (engravingHp != 0) 'engravingHp': engravingHp,
  };
  factory Fighter.fromJson(Json j) => Fighter(
    j['id'],
    j['name'],
    j['world'],
    number(j, 'attack', 0),
    hp: (j['hp'] as num?)?.toDouble(),
    defense: number(j, 'defense', 0),
    rarity: j['rarity'] ?? '',
    art: j['art'] ?? '',
    owned: j['owned'] == true,
    abilities: decodeList(j['abilities'], Ability.fromJson),
    averages: numbers(j['averages']),
    positions: positionNumbers(j['positions']),
    evolution:
        EvolutionStage.values
            .where((stage) => stage.name == j['evolution'])
            .firstOrNull ??
        EvolutionStage.none,
    engravingType:
        EngravingType.values
            .where((type) => type.name == j['engravingType'])
            .firstOrNull ??
        EngravingType.none,
    engravingGrade: j['engravingGrade'] as String?,
    engravingAbility: number(j, 'engravingAbility', 0),
    engravingAttack: number(j, 'engravingAttack', 0),
    engravingHp: number(j, 'engravingHp', 0),
  );
}

class Team {
  const Team(
    this.id,
    this.name,
    this.members, {
    this.locks = const {},
    this.locationId,
    this.itemIds = const {},
  });
  final String id, name;
  final List<String> members;
  final Set<String> locks;
  final String? locationId;
  final Map<String, String> itemIds;

  Team withLocation(String? value) => Team(
    id,
    name,
    members,
    locks: locks,
    locationId: value,
    itemIds: itemIds,
  );

  Team withItems(Map<String, String> value) => Team(
    id,
    name,
    members,
    locks: locks,
    locationId: locationId,
    itemIds: value,
  );

  Json toJson() => {
    'id': id,
    'name': name,
    'members': members,
    'locks': locks.toList(),
    'locationId': locationId,
    'itemIds': itemIds,
  };
  factory Team.fromJson(Json j) => Team(
    j['id'],
    j['name'],
    List<String>.from(j['members']),
    locks: Set<String>.from(j['locks'] ?? []),
    locationId: j['locationId'],
    itemIds: Map<String, String>.from(j['itemIds'] ?? const {}),
  );
}

class Synergy {
  const Synergy(this.world, this.slots, this.attack, {this.everyone = true});
  const Synergy.allWorlds(this.slots, this.attack, {this.everyone = true})
    : world = '';
  bool get appliesToAllWorlds => world.isEmpty;
  final String world;
  final int slots;
  final double attack;
  final bool everyone;
  Json toJson() => {
    'world': world,
    'slots': slots,
    'attack': attack,
    'everyone': everyone,
  };
  factory Synergy.fromJson(Json j) => Synergy(
    j['world'],
    integer(j, 'slots', 4),
    number(j, 'attack', 0),
    everyone: j['everyone'] != false,
  );
}

List<Synergy> activeSynergies(List<Fighter> team, List<Synergy> rules) {
  final counts = <String, (String, int)>{};
  for (final fighter in team) {
    final key = fighter.world.toLowerCase();
    if (key.isEmpty) continue;
    counts.update(
      key,
      (current) => (current.$1, current.$2 + 1),
      ifAbsent: () => (fighter.world, 1),
    );
  }
  final active = <Synergy>[];
  Synergy? shared;
  for (final key in (counts.keys.toList()..sort())) {
    final (world, count) = counts[key]!;
    Synergy? best;
    for (final rule in rules) {
      if (count < rule.slots) continue;
      if (rule.appliesToAllWorlds) {
        if (shared == null || shared.slots < rule.slots) {
          shared = Synergy(
            world,
            rule.slots,
            rule.attack,
            everyone: rule.everyone,
          );
        }
      } else if (rule.world.toLowerCase() == key &&
          (best == null || best.slots < rule.slots)) {
        best = rule;
      }
    }
    if (best != null) active.add(best);
  }
  if (shared != null &&
      !active.any(
        (rule) => rule.world.toLowerCase() == shared!.world.toLowerCase(),
      )) {
    active.add(shared);
  }
  return active;
}

class Raid {
  const Raid({
    this.enemies = 5,
    this.enemyAttack,
    this.enemyHp,
    this.defense = 0,
    this.waves = 3,
    this.turns = 150,
    this.growth = .12,
    this.seed = 73,
    this.enemyFirst = false,
    this.multiplicative = false,
    this.areaCrit = true,
    this.counterCrit = false,
    this.lethalCounter = false,
    this.burnStacks = false,
    this.burnPersists = true,
    this.reserveSupport = true,
    this.lateTransform = false,
    this.auraPersists = false,
    this.reserveHeal = true,
    this.growthBefore = false,
    this.overflow = false,
    this.abilities = const [],
  });
  final int enemies, waves, turns, seed;
  final double? enemyAttack, enemyHp;
  final double defense, growth;
  final bool enemyFirst,
      multiplicative,
      areaCrit,
      counterCrit,
      lethalCounter,
      burnStacks,
      burnPersists,
      reserveSupport,
      lateTransform,
      auraPersists,
      reserveHeal,
      growthBefore,
      overflow;
  final List<Ability> abilities;
  ({double attack, double hp}) enemyStats(
    Iterable<Fighter> reference, {
    double attackMultiplier = CombatRules.enemyAttackMultiplier,
    bool useConfiguredAttack = true,
  }) {
    var total = 0.0, count = 0;
    for (final card in reference) {
      total += card.attack;
      count++;
    }
    final attack =
        (useConfiguredAttack ? enemyAttack : null) ??
        (count == 0 ? 0.0 : total / count * attackMultiplier);
    return (attack: attack, hp: enemyHp ?? max(1.0, attack));
  }

  Raid against(Iterable<Fighter> reference, {int? overrideSeed}) {
    final enemy = enemyStats(reference);
    return Raid.fromJson({
      ...toJson(),
      'enemyAttack': enemy.attack,
      'enemyHp': enemy.hp,
      'seed': ?overrideSeed,
    });
  }

  Json toJson() => {
    'enemies': enemies,
    'enemyAttack': enemyAttack,
    'enemyHp': enemyHp,
    'defense': defense,
    'waves': waves,
    'turns': turns,
    'growth': growth,
    'seed': seed,
    'enemyFirst': enemyFirst,
    'multiplicative': multiplicative,
    'areaCrit': areaCrit,
    'counterCrit': counterCrit,
    'lethalCounter': lethalCounter,
    'burnStacks': burnStacks,
    'burnPersists': burnPersists,
    'reserveSupport': reserveSupport,
    'lateTransform': lateTransform,
    'auraPersists': auraPersists,
    'reserveHeal': reserveHeal,
    'growthBefore': growthBefore,
    'overflow': overflow,
    'abilities': abilities.map((a) => a.toJson()).toList(),
  };
  factory Raid.fromJson(Json j) => Raid(
    enemies: integer(j, 'enemies', 5),
    enemyAttack: (j['enemyAttack'] as num?)?.toDouble(),
    enemyHp: (j['enemyHp'] as num?)?.toDouble(),
    defense: number(j, 'defense', 0),
    waves: integer(j, 'waves', 3),
    turns: integer(j, 'turns', 150),
    growth: number(j, 'growth', .12),
    seed: integer(j, 'seed', 73),
    enemyFirst: j['enemyFirst'] == true,
    multiplicative: j['multiplicative'] == true,
    areaCrit: j['areaCrit'] != false,
    counterCrit: j['counterCrit'] == true,
    lethalCounter: j['lethalCounter'] == true,
    burnStacks: j['burnStacks'] == true,
    burnPersists: j['burnPersists'] != false,
    reserveSupport: j['reserveSupport'] != false,
    lateTransform: j['lateTransform'] == true,
    auraPersists: j['auraPersists'] == true,
    reserveHeal: j['reserveHeal'] != false,
    growthBefore: j['growthBefore'] == true,
    overflow: j['overflow'] == true,
    abilities: decodeList(j['abilities'], Ability.fromJson),
  );
}

const averageFields = <String, String>{
  'attacks': 'Attaques effectuées',
  'hits': 'Attaques reçues',
  'enemies': 'Ennemis présents',
  'transformed': 'Part des attaques après transformation (0–1)',
  'reach': 'Probabilité de transformation (0–1)',
  'enemyHp': 'PV max ennemis',
  'burn': 'Activation effective des brûlures (0–1)',
  'duration': 'Durée effective des effets',
  'counter': 'Puissance relative des contre-attaques',
  'aura': 'Tours de bonus collectif actifs',
};

class Averages {
  const Averages({
    this.global = const {
      'attacks': 4,
      'hits': 4,
      'transformed': .5,
      'reach': 1,
      'burn': 1,
      'duration': 2,
      'counter': 1,
      'aura': 20,
      'enemies': 3,
    },
    this.positions = const {
      0: {'enemies': 4.5},
      1: {'enemies': 3},
      2: {'enemies': 2.5},
      3: {'enemies': 1.5},
      4: {'enemies': 1},
    },
  });
  final Map<String, double> global;
  final Map<int, Map<String, double>> positions;
  Map<String, double> resolve(Fighter f, int position) => {
    ...global,
    ...?positions[position],
    ...f.averages,
    ...?f.positions[position],
  };
  Json toJson() => {
    'global': global,
    'positions': positions.map((k, v) => MapEntry('$k', v)),
  };
  factory Averages.fromJson(Json j) => Averages(
    global: numbers(j['global']),
    positions: positionNumbers(j['positions']),
  );
}

double number(Json j, String k, double fallback) =>
    (j[k] as num?)?.toDouble() ?? fallback;
int integer(Json j, String k, int fallback) =>
    (j[k] as num?)?.toInt() ?? fallback;
List<T> decodeList<T>(dynamic value, T Function(Json) decode) =>
    (value as List? ?? const [])
        .map((entry) => decode(Map<String, dynamic>.from(entry as Map)))
        .toList();
Map<String, double> numbers(dynamic value) => (value as Map? ?? const {}).map(
  (k, v) => MapEntry(k as String, (v as num).toDouble()),
);
Map<int, Map<String, double>> positionNumbers(dynamic value) =>
    (value as Map? ?? const {}).map(
      (k, v) => MapEntry(int.parse(k as String), numbers(v)),
    );
