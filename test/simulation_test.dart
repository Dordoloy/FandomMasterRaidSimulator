import 'dart:convert';

import 'package:fandomaster_raid_simulator/domain/ability_catalog.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:fandomaster_raid_simulator/domain/optimization.dart';
import 'package:fandomaster_raid_simulator/domain/recommendation.dart';
import 'package:fandomaster_raid_simulator/domain/simulation.dart';
import 'package:fandomaster_raid_simulator/data/initial.dart';
import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:flutter_test/flutter_test.dart';

const average = AverageSimulationEngine();
const monte = MonteCarloSimulationEngine();
const duel = Raid(
  enemies: 1,
  enemyHp: 10000,
  enemyAttack: 0,
  waves: 1,
  turns: 1,
);
Fighter card(List<Ability> abilities, {double hp = 100, String id = 'a'}) =>
    Fighter(id, id, 'Test', 100, hp: hp, abilities: abilities);
Ability ability(
  Trigger trigger,
  Effect effect, {
  int limit = 0,
  Presence presence = Presence.field,
}) => Ability(
  effect.kind.label,
  trigger,
  [effect],
  limit: limit,
  presence: presence,
);
Result battle(List<Fighter> cards, Raid raid, {int samples = 1}) =>
    monte.run(cards, raid, [], samples, trace: true);
Raid raid(Json values) => Raid.fromJson({...duel.toJson(), ...values});

void main() {
  test('l’étourdissement à l’entrée atteint la réserve selon la cible', () {
    const type = AbilityType.entryStun;
    expect(type.preset!.fields.first.initial, 25);
    expect(() => type.create({'chance': 50.1}), throwsArgumentError);
    expect(() => type.create({'chance': 50, 'target': 2}), throwsArgumentError);

    final scenario = raid({
      'enemies': 2,
      'enemyHp': 70,
      'enemyAttack': 100,
      'enemyFirst': true,
      'turns': 5,
    });
    for (final (target, blocked) in [(0.0, 1), (1.0, 2)]) {
      final model = type.create({'chance': 50, 'target': target});
      expect(model.chance, .5);
      expect(model.limit, 1);
      final stun = Ability.fromJson({...model.toJson(), 'chance': 1});
      final result = battle([
        card([], id: 'Premier', hp: 30),
        card([stun], id: 'Lelouch', hp: 30),
        card([], id: 'Dernier'),
      ], scenario);
      expect(result.cards['Lelouch']!.blocked, blocked);
      final skips = result.log.where(
        (event) => event.message.contains('passe son tour'),
      );
      expect(skips.map((event) => event.turn), target == 0 ? [2] : [2, 4]);
    }
  });

  test('l’affaiblissement réduit aussi l’ATK de l’adversaire de relève', () {
    const type = AbilityType.weakenEnemy;
    expect(type.preset!.fields.single.initial, 7.5);
    expect(() => type.create({'power': 15.1}), throwsArgumentError);
    final result = battle([
      card([
        type.create({'power': 15}),
      ]),
    ], raid({'enemies': 2, 'enemyHp': 45, 'enemyAttack': 100, 'turns': 2}));
    expect(result.kills, 1);
    expect(result.hp, closeTo(49, 1e-8));
  });

  test(
    'l’affaiblissement agit depuis la réserve jusqu’à la défaite du porteur',
    () {
      final debuff = AbilityType.weakenEnemy.create({'power': 15});
      expect(debuff.effects.single.turns, 0);
      expect(debuff.description, isNot(contains('1 t.')));
      final frontline = card([], id: 'Premier', hp: 80);
      final holder = card([debuff], id: 'Porteur');
      final team = [frontline, holder];
      final scenario = raid({
        'enemyAttack': 100,
        'turns': 2,
        'enemyFirst': true,
      });
      expect(battle(team, scenario).hp, closeTo(129, 1e-8));
      expect(
        battle([
          card([debuff], hp: 20),
          frontline,
        ], scenario).hp,
        closeTo(50, 1e-8),
      );

      final estimated = average.run(
        team,
        scenario,
        const Averages(global: {'attacks': 2, 'hits': 2, 'duration': 2}),
        [],
      );
      expect(estimated.cards[frontline.id]!.avoided, closeTo(9, 1e-8));
      final optimizer = const OwnedTeamOptimizer();
      expect(
        optimizer.estimateAttacks(team, scenario)[frontline.id]!.attacks,
        greaterThan(
          optimizer.estimateAttacks([
            frontline,
          ], scenario)[frontline.id]!.attacks,
        ),
      );
    },
  );

  test(
    'l’étourdissement du catalogue fait passer le prochain tour adverse',
    () {
      const type = AbilityType.stun;
      expect(type.preset!.fields.first.initial, 15);
      expect(() => type.create({'chance': 30.1}), throwsArgumentError);
      expect(
        () => type.create({'chance': 15, 'turns': 2}),
        throwsArgumentError,
      );

      final stun = type.create({'chance': 30});
      expect(stun.effects.single.turns, 1);
      final result = battle(
        [
          card([stun]),
        ],
        raid({'enemyAttack': 100, 'turns': 2, 'enemyFirst': true}),
        samples: 4000,
      );
      expect(result.total.blocked, closeTo(.3, .025));
      expect(result.hp, closeTo(49, .75));
    },
  );

  test(
    'la protection d’équipe agit après une perte tant que son porteur vit',
    () {
      const guard = Ability('Protection', Trigger.alive, [
        Effect(Kind.teamGuardAfterLoss, target: Target.allies, value: .007),
      ], presence: Presence.team);
      final fallen = Fighter('fallen', 'Premier', 'Test', 0, hp: 10);
      final protected = Fighter('protected', 'Protégé', 'Test', 0, hp: 100);
      final holder = Fighter(
        'holder',
        'Porteur',
        'Test',
        0,
        hp: 100,
        abilities: [guard],
      );
      final result = battle([
        fallen,
        protected,
        holder,
      ], raid({'enemyAttack': 100, 'turns': 3, 'enemyFirst': true}));
      expect(result.cards['fallen']!.avoided, 0);
      expect(result.cards['protected']!.avoided, closeTo(.42, 1e-8));
    },
  );
  test('la simulation moyenne tient compte du critique copié', () {
    final fighter = card(const [
      Ability('Copie', Trigger.entry, [Effect(Kind.copyOpponent)], limit: 1),
    ]);
    final enemy = const Ability('Critique', Trigger.before, [
      Effect(Kind.critical, value: 2),
    ]);
    final result = average.run(
      [fighter],
      raid({
        'abilities': [enemy.toJson()],
      }),
      const Averages(global: {'attacks': 1}),
      [],
    );
    expect(result.total.direct, 60);
  });
  test('rage gagne un cumul par allié éliminé, y compris en réserve', () {
    final first = Fighter('first', 'Premier', 'Test', 0, hp: 10);
    final second = Fighter('second', 'Deuxième', 'Test', 0, hp: 10);
    final raging = Fighter(
      'rage',
      'Rage',
      'Test',
      100,
      hp: 100,
      abilities: [
        const Ability('Rage', Trigger.alive, [
          Effect(Kind.rage, value: .15, stacks: 1),
        ], presence: Presence.team),
      ],
    );
    final result = battle([
      first,
      second,
      raging,
    ], raid({'enemyAttack': 100, 'turns': 3, 'enemyFirst': true}));
    expect(result.cards['rage']!.direct, closeTo(69, .0001));
  });
  test('copie à l’entrée et conserve une seule capacité après la victoire', () {
    final fighter = card(const [
      Ability('Copie', Trigger.entry, [Effect(Kind.copyOpponent)], limit: 1),
    ]);
    final result = battle(
      [fighter],
      raid({
        'enemies': 2,
        'enemyHp': 40,
        'turns': 2,
        'abilities': [
          const Ability('Critique adverse', Trigger.before, [
            Effect(Kind.critical, value: 2),
          ]).toJson(),
        ],
      }),
    );
    expect(result.total.direct, 80);
    expect(
      result.log.where(
        (event) => event.message.contains('copie Critique adverse'),
      ),
      hasLength(1),
    );
  });
  test('percée touche uniquement la carte suivante', () {
    final fighter = card([
      Ability('Percée', Trigger.before, [
        Effect(Kind.pierce, target: Target.others, value: .8),
      ]),
    ]);
    final result = battle([fighter], raid({'enemies': 3, 'enemyHp': 1000}));
    expect(result.total.direct, 30);
    expect(result.total.area, 24);
    expect(battle([fighter], duel).total.area, 0);
    final averageResult = average.run(
      [fighter],
      raid({'enemies': 3, 'enemyHp': 1000}),
      const Averages(global: {'attacks': 1, 'enemies': 3}, positions: {}),
      [],
    );
    expect(averageResult.total.area, 24);
  });
  test('initiative permet de frapper avant un ennemi qui joue en premier', () {
    final fighter = card(const [
      Ability('Initiative', Trigger.active, [Effect(Kind.initiative)]),
    ]);
    final result = battle([
      fighter,
    ], raid({'enemyFirst': true, 'enemyAttack': 1000}));
    expect(result.total.direct, 30);
    expect(
      battle([
        card([]),
      ], raid({'enemyFirst': true, 'enemyAttack': 1000})).total.direct,
      0,
    );
  });
  test(
    'le vol de vie compte les dégâts utiles, y compris les dégâts de zone',
    () {
      final team = [
        card([
          ability(Trigger.active, const Effect(Kind.lifeSteal, value: .35)),
          ability(
            Trigger.before,
            const Effect(Kind.area, target: Target.others, value: .5),
          ),
        ]),
      ];
      final result = battle(
        team,
        raid({
          'enemyFirst': true,
          'enemyAttack': 100,
          'enemies': 2,
          'enemyHp': 12,
          'defense': 10,
        }),
      );
      expect(result.total.direct, 12);
      expect(result.total.area, 10);
      expect(result.total.heals, closeTo(7.7, 1e-9));
    },
  );

  test('le vol de vie ignore les dégâts absorbés et respecte les PV max', () {
    final team = [
      card([ability(Trigger.active, const Effect(Kind.lifeSteal, value: .35))]),
    ];
    final blocked = battle(
      team,
      raid({
        'enemyFirst': true,
        'enemyAttack': 100,
        'abilities': [
          ability(
            Trigger.combat,
            const Effect(Kind.shield, value: 30),
          ).toJson(),
        ],
      }),
    );
    expect(blocked.total.damage, 0);
    expect(blocked.total.heals, 0);
    final capped = battle(team, raid({'enemyFirst': true, 'enemyAttack': 1}));
    expect(capped.total.heals, closeTo(.3, 1e-9));
  });
  test(
    'le critique moyen utilise la probabilité une seule fois et converge en Monte-Carlo',
    () {
      final team = [
        card([
          ability(
            Trigger.before,
            const Effect(Kind.critical, value: 2, chance: .2),
          ),
        ]),
      ];
      final config = const Averages(global: {'attacks': 1}, positions: {});
      expect(average.run(team, duel, config, []).total.direct, 36);
      expect(battle(team, duel, samples: 4000).total.direct, closeTo(36, .6));
    },
  );

  test('les dégâts de zone sont conservés quand la deuxième cible entre', () {
    final team = [
      card([
        ability(
          Trigger.before,
          const Effect(Kind.area, target: Target.others, value: .5),
        ),
      ]),
    ];
    final result = battle(
      team,
      raid({'enemies': 2, 'turns': 2, 'enemyHp': 27}),
    );
    expect(result.total.direct, 39);
    expect(result.total.area, 15);
    expect(result.kills, 2);
  });

  test('transformation au seuil puis gain d’ATK et soin plafonné', () {
    final fighter = card(const [
      Ability(
        'Mutation',
        Trigger.threshold,
        [
          Effect(Kind.transform),
          Effect(Kind.heal, basis: Basis.health, value: 1),
          Effect(Kind.attack, value: .5),
        ],
        threshold: .5,
        limit: 1,
      ),
    ]);
    final result = battle([fighter], raid({'enemyAttack': 200, 'turns': 2}));
    expect(result.cards['a']!.transformed, 1);
    expect(result.total.direct, 75);
    expect(result.total.heals, 60);
    expect(result.hp, 40);
  });

  test(
    'bouclier, résurrection à usage unique et passage à la carte suivante',
    () {
      final first = card([
        ability(Trigger.combat, const Effect(Kind.shield, value: 25)),
        ability(Trigger.death, const Effect(Kind.revive, value: .30), limit: 1),
      ]);
      final result = battle([
        first,
        card([], id: 'b'),
      ], raid({'enemyAttack': 500, 'turns': 4}));
      expect(result.cards['a']!.shield, 25);
      expect(
        result.log.where((e) => e.message.contains('ressuscite')),
        hasLength(1),
      );
      expect(result.cards['b']!.attacks, 1);
    },
  );

  test('esquive et contre-attaque sans réaction récursive', () {
    final dodger = card([ability(Trigger.active, const Effect(Kind.dodge))]);
    expect(battle([dodger], raid({'enemyAttack': 250})).total.avoided, 75);
    final counter = ability(
      Trigger.hit,
      const Effect(Kind.counter, target: Target.enemy, value: .5),
    );
    final result = battle(
      [
        card([counter]),
      ],
      raid({
        'enemyAttack': 20,
        'abilities': [counter.toJson()],
      }),
    );
    expect(result.total.counters, 1);
    expect(result.total.counter, 15);
  });

  test('un bouclier posé reste après la mort du lanceur', () {
    final protector = card([
      ability(
        Trigger.combat,
        const Effect(Kind.shield, target: Target.ally, value: 25),
        presence: Presence.team,
      ),
    ]);
    final result = battle([
      protector,
      card([], id: 'b'),
    ], raid({'enemyAttack': 400, 'turns': 2}));
    expect(result.cards['a']!.shield, 25);
    expect(result.hp, 5);
  });

  test('brûlure sur deux fins de tour et bonus progressif plafonné', () {
    final burn = ability(
      Trigger.after,
      const Effect(Kind.burn, target: Target.enemy, value: .1, turns: 2),
      limit: 1,
    );
    final growth = ability(
      Trigger.turn,
      const Effect(Kind.growth, value: .1, stacks: 2, rule: StackRule.stack),
    );
    final result = battle([
      card([burn, growth]),
    ], raid({'enemyHp': 1000, 'turns': 4}));
    expect(result.total.status, 200);
    expect(result.total.direct, closeTo(141, .001));
  });

  test('la baisse d’ATK prend fin avec la brûlure ou sa purification', () {
    final burn = ability(
      Trigger.after,
      const Effect(
        Kind.burn,
        target: Target.enemy,
        value: .01,
        turns: 2,
        attackReduction: .5,
      ),
      limit: 1,
    );
    final team = [
      card([burn]),
    ];
    final result = battle(team, raid({'enemyAttack': 100, 'turns': 3}));
    expect(result.hp, 40); // 15, 15 puis 30 dégâts.
    expect(result.total.status, 200);

    final cleanse = ability(Trigger.turn, const Effect(Kind.cleanse));
    final purified = battle(
      team,
      raid({
        'enemyAttack': 100,
        'turns': 3,
        'abilities': [cleanse.toJson()],
      }),
    );
    expect(purified.hp, 25); // 15 puis deux coups de 30 dégâts.
    expect(purified.total.status, 100);

    final estimated = average.run(
      team,
      raid({'enemyAttack': 100, 'turns': 3}),
      const Averages(global: {'attacks': 3, 'hits': 3, 'duration': 2}),
      [],
    );
    expect(estimated.total.avoided, closeTo(30, .001));
  });

  test(
    'une réduction d’ATK autonome diminue les coups sans infliger de dégâts',
    () {
      final weaken = ability(
        Trigger.after,
        const Effect(
          Kind.attackDown,
          target: Target.enemy,
          value: .5,
          turns: 2,
        ),
        limit: 1,
      );
      final team = [
        card([Ability.fromJson(weaken.toJson())]),
      ];
      final scenario = raid({'enemyAttack': 100, 'turns': 3});
      final result = battle(team, scenario);
      expect(result.hp, 40); // 15, 15 puis 30 dégâts.
      expect(result.total.status, 0);

      final estimated = average.run(
        team,
        scenario,
        const Averages(global: {'attacks': 3, 'hits': 3, 'duration': 2}),
        [],
      );
      expect(estimated.total.avoided, closeTo(30, .001));
      final forecast = const OwnedTeamOptimizer().estimateAttacks(
        team,
        scenario,
      )['a']!;
      expect(forecast.attacks, greaterThan(forecast.withoutAbilities));

      final atEnd = ability(
        Trigger.end,
        const Effect(
          Kind.attackDown,
          target: Target.enemy,
          value: .5,
          turns: 1,
        ),
        limit: 1,
      );
      expect(
        battle([
          card([atEnd]),
        ], scenario).hp,
        25,
      ); // 30, 15 puis 30 dégâts.
    },
  );

  test('aura de réserve et perte du bonus à la mort du lanceur', () {
    final aura = ability(
      Trigger.alive,
      const Effect(Kind.attack, target: Target.allies, value: .5),
      presence: Presence.team,
    );
    final support = card([aura], hp: 10, id: 'b');
    expect(battle([card([]), support], duel).total.direct, 45);
    expect(
      battle([card([]), support], raid({'reserveSupport': false})).total.direct,
      30,
    );
    final result = battle([
      support,
      card([]),
    ], raid({'enemyAttack': 100, 'turns': 2, 'enemyFirst': true}));
    expect(result.total.direct, 60);
    expect(
      battle(
        [support, card([])],
        raid({
          'enemyAttack': 100,
          'turns': 2,
          'enemyFirst': true,
          'auraPersists': true,
        }),
      ).total.direct,
      90,
    );
  });

  test('la régénération personnelle se déclenche sur le terrain', () {
    final heal = ability(Trigger.turn, const Effect(Kind.heal, value: 30));
    final team = [
      card([]),
      card([heal], id: 'healer'),
    ];
    final beforeEntry = battle(team, raid({'enemyAttack': 200, 'turns': 2}));
    expect(beforeEntry.cards['healer']!.heals, 0);

    final afterEntry = battle(team, raid({'enemyAttack': 200, 'turns': 4}));
    expect(afterEntry.cards['a']!.attacks, 2);
    expect(afterEntry.cards['healer']!.heals, 30);
  });

  test(
    'le soin par tour d’un allié fonctionne depuis la réserve et cesse à la mort',
    () {
      final heal = ability(
        Trigger.turn,
        const Effect(
          Kind.heal,
          target: Target.injured,
          basis: Basis.attack,
          value: .30,
        ),
      );
      final healer = card([heal], id: 'healer');
      const front = Fighter('a', 'Allié', 'Test', 250, hp: 100);
      final reserve = battle([
        front,
        healer,
      ], raid({'enemyAttack': 200, 'turns': 3}));
      expect(reserve.cards['a']!.attacks, 3);
      expect(reserve.cards['healer']!.attacks, 0);
      expect(reserve.cards['healer']!.heals, 60);
      final afterDeath = battle([
        healer,
        front,
      ], raid({'enemyAttack': 200, 'turns': 5}));
      expect(afterDeath.cards['a']!.attacks, 2);
      expect(afterDeath.cards['healer']!.heals, 60);
    },
  );

  test('paliers non cumulatifs et reproductibilité', () {
    expect(
      activeSynergies(
        initialCards.take(4).toList(),
        initialSynergies,
      ).single.attack,
      .05,
    );
    expect(
      activeSynergies(
        initialCards.take(5).toList(),
        initialSynergies,
      ).single.attack,
      .08,
    );
    final team = initialCards.take(5).toList();
    final first = battle(team, const Raid(), samples: 40);
    final second = battle(team, const Raid(), samples: 40);
    expect(first.total.damage, second.total.damage);
    expect(first.log.map((e) => e.message), second.log.map((e) => e.message));
  });

  test('30 240 placements distincts et contraintes de composition', () {
    const engine = TeamOptimizationEngine();
    const search = SearchRequest(
      initialCards,
      Raid(),
      Averages(),
      initialSynergies,
    );
    expect(engine.lineups(search).length, 30240);
    const fixed = SearchRequest(
      initialCards,
      Raid(),
      Averages(),
      initialSynergies,
      locked: {1: 'yamamoto'},
      required: {'guts'},
      world: 'Bleach',
      minimum: 4,
      hybrid: false,
    );
    final result = engine.run(fixed, (_) {});
    expect(result.global, isTrue);
    expect(result.ranking, hasLength(10));
    for (final c in result.ranking) {
      expect(c.team[1].id, 'yamamoto');
      expect(c.team.where((f) => f.world == 'Bleach'), hasLength(4));
      expect(c.team.any((f) => f.id == 'guts'), isTrue);
    }
  });

  test('le transfert ne se produit qu’après une élimination confirmée', () {
    final rules = raid({'enemies': 2, 'enemyHp': 15, 'overflow': true});
    final result = battle([card([])], rules);
    expect(result.total.direct, 30);
    expect(result.total.raw, 30);
    expect(result.kills, 2);
    final revive = ability(
      Trigger.death,
      const Effect(Kind.revive, value: .3),
      limit: 1,
    );
    final restored = battle(
      [card([])],
      raid({
        ...rules.toJson(),
        'abilities': [revive.toJson()],
      }),
    );
    expect(restored.total.direct, 15);
    expect(restored.kills, 0);
  });

  test('les boucliers temporaires expirent et créditent le lanceur', () {
    final shield = ability(
      Trigger.combat,
      const Effect(Kind.shield, target: Target.allies, value: 40, turns: 1),
      presence: Presence.team,
    );
    final result = battle([
      card([]),
      card([shield], id: 'b'),
    ], raid({'enemyAttack': 100, 'turns': 2}));
    expect(result.cards['b']!.shield, 30);
    expect(result.cards['a']!.shield, 0);
    expect(result.hp, 170);
  });

  test('la validation hybride utilise le nombre de combats demandé', () {
    const engine = TeamOptimizationEngine();
    final request = SearchRequest(
      initialCards.take(5).toList(),
      const Raid(enemies: 1, enemyHp: 1000, enemyAttack: 100, waves: 1),
      const Averages(),
      initialSynergies,
      limit: 3,
      samples: 20,
    );
    final result = engine.run(request, (_) {});
    expect(result.exhaustive, isTrue);
    expect(result.global, isFalse);
    expect(result.evaluated, 120);
    expect(result.ranking, hasLength(3));
    expect(
      result.ranking.every((candidate) => candidate.result.samples == 20),
      isTrue,
    );
  });

  test(
    'les règles communes estiment les PV vides et les deux combattants frappent à 30 %',
    () {
      const hero = Fighter('hero', 'Héros', 'Test', 100);
      expect(hero.maxHp, 100);
      final defaultRaid = const Raid(enemies: 1, turns: 1, waves: 1);
      final enemies = defaultRaid.enemyStats([hero]);
      expect(enemies.attack, 105);
      expect(enemies.hp, 105);
      final result = battle([hero], defaultRaid);
      expect(result.total.direct, 30);
      expect(result.hp, 68.5);
      final theoretical = average.run(
        [hero],
        defaultRaid,
        const Averages(global: {'attacks': 1}, positions: {}),
        [],
      );
      expect(theoretical.total.direct, 30);
    },
  );

  test(
    'les anciens réglages par défaut sont recalculés et les valeurs personnalisées restent',
    () {
      final snapshot = const Library().toJson()
        ..['version'] = 3
        ..['raid'] = {
          ...const Raid().toJson(),
          'enemyAttack': 850,
          'enemyHp': 4500,
          'fallbackHp': 3200,
        }
        ..['profiles'] = {
          'Mes réglages': const Raid(enemyAttack: 1400, enemyHp: 1300).toJson(),
        };
      final parsed = Library.parse(const JsonEncoder().convert(snapshot));
      expect(parsed.raid.enemyAttack, isNull);
      expect(parsed.raid.enemyHp, isNull);
      expect(parsed.profiles['Mes réglages']!.enemyAttack, 1400);
      expect(parsed.profiles['Mes réglages']!.enemyHp, 1300);
    },
  );

  test('la sauvegarde JSON conserve les capacités et les positions', () {
    const library = Library();
    final restored = Library.parse(library.export());
    expect(restored.export(), library.export());
    expect(restored.cards.firstWhere((f) => f.id == 'toshiro').hp, isNull);
    expect(restored.cards.firstWhere((f) => f.id == 'yhwach').hp, 1401);
  });
}
