import '../domain/models.dart';

const initialCards = [
  Fighter(
    'toshiro',
    'Toshiro',
    'Bleach',
    1444,
    abilities: [
      Ability('Gel', Trigger.after, [
        Effect(Kind.freeze, target: Target.enemy, chance: .29, turns: 1),
      ]),
      Ability('Résistance', Trigger.active, [Effect(Kind.resist, value: .14)]),
      Ability('Attaque de zone', Trigger.before, [
        Effect(Kind.area, target: Target.others, value: .20),
      ]),
    ],
  ),
  Fighter(
    'yhwach',
    'Yhwach',
    'Bleach',
    1422,
    hp: 1401,
    abilities: [
      Ability('Retour à la vie', Trigger.death, [
        Effect(Kind.revive, value: .30),
      ], limit: 1),
      Ability('Critique', Trigger.before, [
        Effect(Kind.critical, value: 1.8, chance: .20),
      ]),
      Ability('Esquive', Trigger.active, [Effect(Kind.dodge, chance: .20)]),
    ],
  ),
  Fighter(
    'ichigo',
    'Ichigo',
    'Bleach',
    1502,
    hp: 1498,
    abilities: [
      Ability('Transformation', Trigger.threshold, [
        Effect(Kind.transform),
        Effect(Kind.heal, value: .35, basis: Basis.health),
        Effect(Kind.attack, value: .45, persistent: true),
      ], limit: 1),
      Ability('Critique', Trigger.before, [
        Effect(Kind.critical, value: 2, chance: .20),
      ]),
    ],
  ),
  Fighter(
    'yamamoto',
    'Yamamoto',
    'Bleach',
    1421,
    hp: 1400,
    abilities: [
      Ability('Brûlure', Trigger.after, [
        Effect(
          Kind.burn,
          target: Target.enemy,
          value: .08,
          chance: .50,
          turns: 2,
          stacks: 2,
        ),
      ]),
      Ability('Attaque de zone', Trigger.before, [
        Effect(Kind.area, target: Target.others, value: .20),
      ]),
      Ability('Aura offensive', Trigger.alive, [
        Effect(Kind.attack, target: Target.allies, value: .05),
      ], presence: Presence.team),
    ],
  ),
  Fighter(
    'kisuke',
    'Kisuke',
    'Bleach',
    1422,
    hp: 1401,
    abilities: [
      Ability('Bouclier collectif', Trigger.combat, [
        Effect(
          Kind.shield,
          target: Target.allies,
          value: .08,
          basis: Basis.health,
        ),
      ], presence: Presence.team),
      Ability('Soin', Trigger.turn, [
        Effect(
          Kind.heal,
          target: Target.injured,
          value: .03,
          basis: Basis.attack,
        ),
      ], presence: Presence.team),
      Ability('Purification', Trigger.turn, [
        Effect(Kind.cleanse, target: Target.allies, chance: .30),
      ], presence: Presence.team),
    ],
  ),
  Fighter(
    'kenpachi',
    'Kenpachi',
    'Bleach',
    1422,
    hp: 1401,
    abilities: [
      Ability('Transformation', Trigger.threshold, [
        Effect(Kind.transform),
        Effect(Kind.heal, value: .35, basis: Basis.health),
        Effect(Kind.attack, value: .55, persistent: true),
      ], limit: 1),
      Ability('Montée en puissance', Trigger.turn, [
        Effect(Kind.growth, value: .10, stacks: 3, rule: StackRule.stack),
      ], transformed: true),
    ],
  ),
  Fighter(
    'guts',
    'Guts',
    'Berserk',
    1438,
    hp: 1438,
    abilities: [
      Ability(
        'Transformation',
        Trigger.threshold,
        [
          Effect(Kind.transform),
          Effect(Kind.heal, value: .22, basis: Basis.health),
          Effect(Kind.attack, value: .35, persistent: true),
          Effect(Kind.resist, value: .12, persistent: true),
        ],
        limit: 1,
        threshold: .45,
      ),
      Ability('Contre-attaque', Trigger.hit, [
        Effect(Kind.counter, target: Target.enemy, value: 1, chance: .26),
      ]),
      Ability('Critique', Trigger.before, [
        Effect(Kind.critical, value: 1.9, chance: .20),
      ]),
    ],
  ),
  Fighter(
    'hogsiohukp',
    'Qifrey',
    "L'Atelier des sorciers",
    1458,
    hp: 1423,
    rarity: 'Mythique',
    abilities: [
      Ability(
        'Contre-attaque',
        Trigger.hit,
        [Effect(Kind.counter, target: Target.enemy, value: .5)],
        chance: .26,
        catalogId: 'counter',
        catalogValues: {'chance': 26, 'multiplier': .5},
      ),
    ],
  ),
  Fighter(
    'hogsq4o398',
    'Asakura Hao',
    'Shaman King',
    1438,
    hp: 1438,
    rarity: 'Mythique',
    abilities: [
      Ability('Brûlure', Trigger.after, [
        Effect(Kind.burn, target: Target.enemy, value: .08, turns: 3),
      ], chance: .45),
      Ability(
        'Dégâts de zone',
        Trigger.before,
        [Effect(Kind.area, target: Target.others, value: .2)],
        catalogId: 'area',
        catalogValues: {'power': 20},
      ),
      Ability(
        'Réduction des dégâts',
        Trigger.active,
        [Effect(Kind.resist, value: .12)],
        catalogId: 'resist',
        catalogValues: {'power': 12},
      ),
    ],
  ),
  Fighter(
    'hogykowijj',
    'Seth',
    'Radiant',
    1438,
    hp: 1438,
    rarity: 'Mythique',
    abilities: [
      Ability(
        'Attaque croissante par tour',
        Trigger.turn,
        [Effect(Kind.growth, value: .06, stacks: 3, rule: StackRule.stack)],
        catalogId: 'growth',
        catalogValues: {'power': 6, 'stacks': 3},
      ),
      Ability(
        'Dégâts de zone',
        Trigger.before,
        [Effect(Kind.area, target: Target.others, value: .12)],
        catalogId: 'area',
        catalogValues: {'power': 12},
      ),
      Ability(
        'Transformation',
        Trigger.threshold,
        [
          Effect(Kind.transform),
          Effect(Kind.heal, value: .2, basis: Basis.health),
          Effect(Kind.attack, value: .31, persistent: true),
          Effect(Kind.resist, persistent: true),
        ],
        limit: 1,
        catalogId: 'transformation',
        catalogValues: {'threshold': 35, 'heal': 20, 'attack': 31, 'resist': 0},
      ),
    ],
  ),
];

const initialPortraits = {
  'toshiro': 'toshiro.jpg',
  'yhwach': 'yhwach.jpg',
  'ichigo': 'ichigo.jpg',
  'yamamoto': 'yamamoto.jpg',
  'kisuke': 'kisuke.jpg',
  'kenpachi': 'kenpachi.jpg',
  'guts': 'guts.jpg',
  'hogsiohukp': 'qifrey.png',
  'hogsq4o398': 'asakura-hao.jpg',
  'hogykowijj': 'seth.jpg',
};

const initialTeams = [
  Team('bleach', 'Escouade Bleach', [
    'toshiro',
    'yamamoto',
    'yhwach',
    'ichigo',
    'kenpachi',
  ]),
  Team('mixed', 'Escouade mixte', [
    'yamamoto',
    'toshiro',
    'guts',
    'yhwach',
    'ichigo',
  ]),
];
const initialSynergies = [
  Synergy.allWorlds(2, .01),
  Synergy.allWorlds(3, .03),
  Synergy.allWorlds(4, .05),
  Synergy.allWorlds(5, .08),
];

const initialItems = [
  LoadoutBonus(
    'hyorinmaru',
    'Hyōrinmaru',
    [
      Ability('Gel de la cible', Trigger.after, [
        Effect(Kind.freeze, target: Target.enemy, chance: .11, turns: 1),
      ]),
      Ability('Protection contre le gel et l’étourdissement', Trigger.active, [
        Effect(Kind.controlResist, value: .07),
      ]),
    ],
    world: 'Bleach',
    rarity: 'Ultra rare',
    worldAttack: .04,
  ),
  LoadoutBonus(
    'tengen-blades',
    'Doubles lames de Tengen',
    [
      Ability('Deux frappes', Trigger.before, [
        Effect(Kind.multiHit, value: .51, stacks: 2),
      ]),
      Ability('Coup critique', Trigger.before, [
        Effect(Kind.critical, chance: .03, value: 1.8),
      ]),
    ],
    world: 'Demon Slayer',
    rarity: 'Ultra rare',
    worldAttack: .04,
  ),
  LoadoutBonus(
    'hogyoku',
    'Hōgyoku',
    [
      Ability(
        'Évolution',
        Trigger.evolution,
        [
          Effect(Kind.heal, value: .23, basis: Basis.health),
          Effect(Kind.attack, value: .28, persistent: true),
          Effect(Kind.resist, value: .05, persistent: true),
        ],
        threshold: .4,
        limit: 1,
      ),
    ],
    world: 'Bleach',
    rarity: 'Légendaire',
    attackModifier: -.12,
    hpModifier: -.06,
    worldAttack: .04,
  ),
  LoadoutBonus(
    'enma',
    'Enma',
    [
      Ability('ATK sous 50 % des PV', Trigger.lowHealth, [
        Effect(Kind.attack, value: .15),
      ], threshold: .5),
      Ability('Coup critique', Trigger.before, [
        Effect(Kind.critical, chance: .10, value: 1.8),
      ]),
    ],
    world: 'One Piece',
    rarity: 'Légendaire',
    hpModifier: -.06,
    worldAttack: .04,
  ),
  LoadoutBonus(
    'potara',
    'Boucles Potara',
    [
      Ability(
        'Accord des deux guerriers · Soin',
        Trigger.turn,
        [
          Effect(
            Kind.heal,
            target: Target.allies,
            value: .002,
            basis: Basis.health,
          ),
        ],
        presence: Presence.team,
        requiresWorldAlly: true,
      ),
      Ability(
        'Accord des deux guerriers · ATK',
        Trigger.alive,
        [Effect(Kind.attack, target: Target.allies, value: .03)],
        presence: Presence.team,
        requiresWorldAlly: true,
      ),
    ],
    world: 'Dragon Ball',
    rarity: 'Super rare',
    hpModifier: -.03,
    worldAttack: .04,
  ),
];

const initialLocations = [
  LoadoutBonus(
    'sokyoku-hill',
    'Colline du Sōkyoku',
    [
      Ability('Bouclier de départ', Trigger.combat, [
        Effect(Kind.shield, value: .04, basis: Basis.health),
      ]),
    ],
    world: 'Bleach',
    worldAttack: .04,
  ),
];
