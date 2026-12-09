import 'models.dart';

enum AbilityType {
  critical('Coup critique'),
  multiHit('Coups multiples'),
  pierce('Percée'),
  area('Dégâts de zone'),
  lifeSteal('Vol de vie'),
  resist('Réduction des dégâts'),
  controlResist('Résistance supérieur'),
  reflect('Renvoi des dégâts'),
  regeneration('Régénération'),
  turnShield('Bouclier par tour'),
  tenacity('Ténacité'),
  revive('Résurrection unique'),
  healAlly('Soin d’un allié'),
  healTeam('Soin de l’équipe'),
  attackAura('Aura d’attaque'),
  resistAura('Aura de résistance'),
  weakenEnemy('Affaiblissement adverse'),
  antiHeal('Réduction des soins adverses'),
  teamHp('PV d’équipe au départ'),
  dodge('Esquive'),
  counter('Contre-attaque'),
  execute('Exécution'),
  initiative('Initiative'),
  copyOpponent('Copie de la capacité adverse'),
  shieldBreaker('Brise-bouclier'),
  burn('Brûlure'),
  poison('Poison'),
  stun('Étourdissement'),
  silence('Silence'),
  attackDown('Baisse d’attaque'),
  freeze('Gel'),
  emergencyHeal('Soin d’urgence unique'),
  openingShield('Bouclier de départ'),
  cleanseTeam('Purification d’équipe'),
  fury('Furie sous un seuil de PV'),
  growth('Attaque croissante par tour'),
  rage('Rage à la perte d’un allié'),
  transformation('Transformation'),
  evolution('Évolution de combat'),
  onePunch('One Punch (force au hasard chaque tour)'),
  strongHit('Frappe fort une fois'),
  attackOnce('Boost d’attaque une fois'),
  berserker('Survie du berserker (une fois)'),
  attackByTurn('Attaque selon le tour'),
  defeatExplosion('Explosion à la défaite'),
  defeatTransfer('Bonus transmis à la défaite'),
  entryStun('Étourdissement à l’entrée'),
  entrySilence('Silence à l’entrée'),
  timeStop('Arrêt du temps (une fois)'),
  entrySwap('Permutation à l’entrée'),
  powerSteal('Vol de puissance'),
  bomb('Bombe à retardement'),
  protectiveLink('Lien protecteur'),
  sacrifice('Sacrifice (une fois)'),
  effectMirror('Miroir des effets'),
  mark('Marque'),
  overheal('Soin débordant'),
  retreat('Repli (une fois)'),
  familyDamage('Dégâts contre une famille'),
  teamGuardAfterLoss('Protection d’équipe après la perte d’un allié');

  const AbilityType(this.label);
  final String label;

  AbilityPreset? get preset => _presets[this];

  Ability create(Map<String, double> values) =>
      CatalogAbility(name, label, preset).create(values);
}

class CatalogAbility {
  const CatalogAbility(
    this.id,
    this.label,
    this.preset, {
    this.hasEffects = true,
  });

  final String id, label;
  final AbilityPreset? preset;
  final bool hasEffects;

  static final builtIn = List<CatalogAbility>.unmodifiable(
    AbilityType.values.map(
      (type) => CatalogAbility(
        type.name,
        type.label,
        type.preset,
        hasEffects: type.preset != null,
      ),
    ),
  );

  Ability create(Map<String, double> values) {
    final definition = preset;
    if (definition == null) {
      return Ability(label, Trigger.before, [], catalogId: id);
    }
    final parameters = <String, double>{};
    for (final field in definition.fields) {
      final value = values[field.key] ?? field.defaultValue;
      if (value == null || !field.accepts(value)) {
        throw ArgumentError.value(value, field.key, 'Valeur hors limites');
      }
      parameters[field.key] = value;
    }
    if (id == 'openingShield') {
      final target = values['target'] ?? parameters['target'] ?? 0;
      if (target != 0 && target != 1) {
        throw ArgumentError.value(target, 'target', 'Cible inconnue');
      }
      parameters['target'] = target;
    }
    final ability = definition.build(parameters);
    final effects = id == 'openingShield'
        ? [
            for (final effect in ability.effects)
              Effect.fromJson({
                ...effect.toJson(),
                if (effect.kind == Kind.shield)
                  'target': parameters['target'] == 1 ? 'allies' : 'self',
              }),
          ]
        : ability.effects;
    return Ability(
      label,
      ability.trigger,
      effects,
      chance: ability.chance,
      threshold: ability.threshold,
      limit: ability.limit,
      presence: ability.presence,
      transformed: ability.transformed,
      requiresWorldAlly: ability.requiresWorldAlly,
      catalogId: id,
      catalogValues: parameters,
    ).normalizedCatalog();
  }
}

class AbilityParameter {
  const AbilityParameter(
    this.key,
    this.label, {
    this.min = 0,
    this.max = 100,
    this.initial,
    this.defaultValue,
    this.integer = false,
  });
  final String key, label;
  final double min, max;
  final double? initial, defaultValue;
  final bool integer;

  bool accepts(double value) =>
      value.isFinite &&
      value >= min &&
      value <= max &&
      (!integer || value == value.roundToDouble());
}

class AbilityPreset {
  const AbilityPreset(this.fields, this.build);
  final List<AbilityParameter> fields;
  final Ability Function(Map<String, double>) build;
}

const _chance = AbilityParameter('chance', 'Chances d’activation (%)');
const _power = AbilityParameter('power', 'Puissance (%)');
const _health = AbilityParameter('power', 'Pourcentage des PV max (%)');
const _healing = AbilityParameter('power', 'Soin en % de l’ATK du lanceur');
const _turns = AbilityParameter(
  'turns',
  'Durée (tours)',
  min: 1,
  max: 150,
  integer: true,
);
const _threshold = AbilityParameter('threshold', 'Seuil de PV (%)', min: 1);

double _percent(Map<String, double> values, String key) => values[key]! / 100;

AbilityPreset _effectPreset(
  Kind kind,
  Trigger trigger,
  List<AbilityParameter> fields, {
  Target target = Target.self,
  Basis basis = Basis.fixed,
  int limit = 0,
  Presence presence = Presence.field,
}) => AbilityPreset(
  fields,
  (values) => Ability(
    '',
    trigger,
    [
      Effect(
        kind,
        target: target,
        basis: basis,
        value: values['multiplier'] ?? (values['power'] ?? 0) / 100,
        attackReduction: (values['attackReduction'] ?? 0) / 100,
        turns: values['turns']?.toInt() ?? 0,
        stacks: values['stacks']?.toInt() ?? 1,
        rule: kind == Kind.growth ? StackRule.stack : StackRule.refresh,
      ),
    ],
    chance: (values['chance'] ?? 100) / 100,
    threshold: (values['threshold'] ?? 35) / 100,
    limit: limit,
    presence: presence,
  ),
);

final _presets = <AbilityType, AbilityPreset>{
  AbilityType.entrySilence: _effectPreset(
    Kind.silence,
    Trigger.entry,
    const [
      AbilityParameter('chance', 'Chances d’activation (%)', max: 75),
      _turns,
    ],
    target: Target.enemy,
    limit: 1,
  ),
  AbilityType.attackOnce: AbilityPreset(
    const [
      AbilityParameter('power', 'Puissance (%)', max: 35, initial: 20),
      AbilityParameter(
        'frontTurn',
        'Tour en première ligne',
        min: 1,
        max: 5,
        initial: 1,
        integer: true,
      ),
      AbilityParameter(
        'duration',
        'Durée du boost',
        min: 0,
        max: 1,
        initial: 1,
        integer: true,
      ),
    ],
    (values) => Ability('', Trigger.turn, [
      Effect(
        Kind.attackOnce,
        value: values['power']! / 100,
        stacks: values['frontTurn']!.toInt(),
        turns: values['duration']!.toInt(),
      ),
    ], limit: 1),
  ),
  AbilityType.reflect: _effectPreset(Kind.reflect, Trigger.active, const [
    AbilityParameter('power', 'Dégâts renvoyés (%)', max: 100, initial: 8),
  ]),
  AbilityType.silence: _effectPreset(Kind.silence, Trigger.after, const [
    _chance,
    _turns,
  ], target: Target.enemy),
  AbilityType.strongHit: _effectPreset(Kind.strongHit, Trigger.before, const [
    AbilityParameter(
      'power',
      'ATK de la première frappe (%)',
      max: 1000,
      initial: 120,
    ),
  ], limit: 1),
  AbilityType.teamGuardAfterLoss: _effectPreset(
    Kind.teamGuardAfterLoss,
    Trigger.alive,
    const [AbilityParameter('power', 'Réduction des dégâts (%)', initial: .7)],
    target: Target.allies,
    presence: Presence.team,
  ),
  AbilityType.critical: _effectPreset(Kind.critical, Trigger.before, const [
    AbilityParameter(
      'chance',
      'Chances d’activation (%)',
      max: 35,
      initial: 17.5,
    ),
    AbilityParameter(
      'multiplier',
      'Multiplicateur',
      min: 1,
      max: 3,
      initial: 1,
    ),
  ]),
  AbilityType.multiHit: _effectPreset(Kind.multiHit, Trigger.before, const [
    AbilityParameter(
      'stacks',
      'Nombre de coups',
      min: 2,
      max: 5,
      integer: true,
    ),
    AbilityParameter('power', 'ATK par coup (%)'),
  ]),
  AbilityType.area: _effectPreset(Kind.area, Trigger.before, const [
    _power,
  ], target: Target.others),
  AbilityType.initiative: _effectPreset(
    Kind.initiative,
    Trigger.active,
    const [],
  ),
  AbilityType.copyOpponent: _effectPreset(
    Kind.copyOpponent,
    Trigger.entry,
    const [],
    limit: 1,
  ),
  AbilityType.pierce: _effectPreset(Kind.pierce, Trigger.before, const [
    AbilityParameter('power', 'Puissance (% des dégâts)', max: 80),
  ], target: Target.others),
  AbilityType.lifeSteal: _effectPreset(Kind.lifeSteal, Trigger.active, const [
    AbilityParameter(
      'power',
      'PV volés (% des dégâts infligés)',
      max: 35,
      initial: 17.5,
    ),
  ]),
  AbilityType.resist: _effectPreset(Kind.resist, Trigger.active, const [
    _power,
  ]),
  AbilityType.controlResist:
      _effectPreset(Kind.controlResist, Trigger.active, const [
        AbilityParameter(
          'power',
          'Résistance au gel et à l’étourdissement (%)',
          max: 35,
        ),
      ]),
  AbilityType.regeneration: _effectPreset(Kind.heal, Trigger.turn, const [
    _health,
  ], basis: Basis.health),
  AbilityType.turnShield: _effectPreset(Kind.shield, Trigger.turn, const [
    _health,
  ], basis: Basis.health),
  AbilityType.revive: _effectPreset(Kind.revive, Trigger.death, const [
    _health,
  ], limit: 1),
  AbilityType.healAlly: _effectPreset(
    Kind.heal,
    Trigger.turn,
    const [_healing],
    target: Target.injured,
    basis: Basis.attack,
    presence: Presence.team,
  ),
  AbilityType.healTeam: _effectPreset(
    Kind.heal,
    Trigger.turn,
    const [_health],
    target: Target.allies,
    basis: Basis.health,
    presence: Presence.team,
  ),
  AbilityType.attackAura: _effectPreset(
    Kind.attack,
    Trigger.alive,
    const [_power],
    target: Target.allies,
    presence: Presence.team,
  ),
  AbilityType.resistAura: _effectPreset(
    Kind.resist,
    Trigger.alive,
    const [_power],
    target: Target.allies,
    presence: Presence.team,
  ),
  AbilityType.dodge: _effectPreset(Kind.dodge, Trigger.active, const [_chance]),
  AbilityType.counter: _effectPreset(Kind.counter, Trigger.hit, const [
    _chance,
    AbilityParameter('multiplier', 'Multiplicateur', min: 0, max: 10),
  ], target: Target.enemy),
  AbilityType.burn: _effectPreset(Kind.burn, Trigger.after, const [
    _health,
    _chance,
    _turns,
    AbilityParameter('attackReduction', 'Réduction d’ATK (%)', defaultValue: 0),
  ], target: Target.enemy),
  AbilityType.poison: _effectPreset(
    Kind.poison,
    Trigger.after,
    const [_health, _chance, _turns],
    target: Target.enemy,
    basis: Basis.health,
  ),
  AbilityType.freeze: _effectPreset(Kind.freeze, Trigger.after, const [
    _chance,
    _turns,
  ], target: Target.enemy),
  AbilityType.stun: _effectPreset(Kind.stun, Trigger.after, const [
    AbilityParameter(
      'chance',
      'Chances d’activation (%)',
      max: 30,
      initial: 15,
    ),
    AbilityParameter(
      'turns',
      'Durée en tours',
      min: 1,
      max: 1,
      initial: 1,
      defaultValue: 1,
      integer: true,
    ),
  ], target: Target.enemy),
  AbilityType.entryStun: AbilityPreset(
    const [
      AbilityParameter(
        'chance',
        'Chances d’activation (%)',
        max: 50,
        initial: 25,
      ),
      AbilityParameter(
        'target',
        'Cible · 0 = actif, 1 = équipe adverse',
        max: 1,
        initial: 0,
        defaultValue: 0,
        integer: true,
      ),
    ],
    (values) => Ability(
      '',
      Trigger.entry,
      [
        const Effect(
          Kind.stun,
          target: Target.enemy,
          turns: 1,
          persistent: true,
        ),
        Effect(
          Kind.stun,
          target: Target.others,
          turns: 1,
          persistent: true,
          chance: values['target']!,
        ),
      ],
      chance: _percent(values, 'chance'),
      limit: 1,
    ),
  ),
  AbilityType.weakenEnemy: _effectPreset(
    Kind.attackDown,
    Trigger.alive,
    const [AbilityParameter('power', 'Puissance (%)', max: 15, initial: 7.5)],
    target: Target.enemies,
    presence: Presence.team,
  ),
  AbilityType.emergencyHeal: _effectPreset(
    Kind.heal,
    Trigger.threshold,
    const [_threshold, _health],
    basis: Basis.health,
    limit: 1,
  ),
  AbilityType.openingShield: _effectPreset(
    Kind.shield,
    Trigger.combat,
    const [_health],
    basis: Basis.health,
    presence: Presence.team,
  ),
  AbilityType.cleanseTeam: _effectPreset(
    Kind.cleanse,
    Trigger.turn,
    const [_chance],
    target: Target.allies,
    presence: Presence.team,
  ),
  AbilityType.fury: _effectPreset(Kind.attack, Trigger.threshold, const [
    _threshold,
    _power,
  ], limit: 1),
  AbilityType.growth: _effectPreset(Kind.growth, Trigger.turn, const [
    _power,
    AbilityParameter('stacks', 'Cumuls max', min: 1, max: 150, integer: true),
  ]),
  AbilityType.rage: _effectPreset(Kind.rage, Trigger.alive, const [
    AbilityParameter('power', 'Puissance (%)', max: 15),
    AbilityParameter('stacks', 'Cumuls max', min: 1, max: 5, integer: true),
  ], presence: Presence.team),
  AbilityType.transformation: AbilityPreset(
    const [
      AbilityParameter('threshold', 'Seuil de PV (%)', max: 90, initial: 45),
      AbilityParameter('heal', 'Récupération de PV (%)', max: 40, initial: 20),
      AbilityParameter('attack', 'Bonus d’ATK (%)', max: 60, initial: 30),
      AbilityParameter(
        'resist',
        'Réduction des dégâts (%)',
        max: 30,
        initial: 15,
      ),
    ],
    (values) => Ability(
      '',
      Trigger.threshold,
      [
        const Effect(Kind.transform),
        Effect(Kind.heal, basis: Basis.health, value: _percent(values, 'heal')),
        Effect(
          Kind.attack,
          value: _percent(values, 'attack'),
          persistent: true,
        ),
        Effect(
          Kind.resist,
          value: _percent(values, 'resist'),
          persistent: true,
        ),
      ],
      threshold: _percent(values, 'threshold'),
      limit: 1,
    ),
  ),
};
