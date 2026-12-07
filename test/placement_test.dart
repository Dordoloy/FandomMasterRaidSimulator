import 'dart:convert';

import 'package:fandomaster_raid_simulator/data/initial.dart';
import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:fandomaster_raid_simulator/domain/ability_catalog.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:fandomaster_raid_simulator/domain/placement.dart';
import 'package:fandomaster_raid_simulator/domain/simulation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = PlacementEngine();

  test('défense et critique sont évalués sur chaque frappe', () {
    final card = Fighter(
      'hero',
      'Héros',
      'Test',
      100,
      abilities: [
        AbilityType.multiHit.create({'stacks': 2, 'power': 50}),
        const Ability('Critique', Trigger.before, [
          Effect(Kind.critical, value: 2, chance: .5),
        ]),
      ],
    );
    const raid = Raid(
      enemies: 1,
      enemyAttack: 0,
      enemyHp: 1000,
      defense: 24,
      waves: 1,
      turns: 1,
    );
    final result = engine.estimateOrder(
      [card],
      attacks: {'hero': 1},
      transformed: {},
      synergies: [],
      raid: raid,
    );
    final average = const AverageSimulationEngine().run(
      [card],
      raid,
      const Averages(global: {'attacks': 1}),
      [],
    );
    final monte = const MonteCarloSimulationEngine().run(
      [card],
      raid,
      [],
      8000,
    );
    expect(result.total, 6);
    expect(average.total.direct, 6);
    expect(monte.total.direct, closeTo(6, .12));
  });

  test(
    'la zone utilise le nombre de cibles et le réglage de critique du profil',
    () {
      const card = Fighter(
        'hero',
        'Héros',
        'Test',
        100,
        abilities: [
          Ability('Zone', Trigger.before, [
            Effect(Kind.area, target: Target.others, value: .5),
          ]),
          Ability('Critique', Trigger.before, [
            Effect(Kind.critical, value: 2),
          ]),
        ],
      );
      const raid = Raid(
        enemies: 2,
        enemyAttack: 0,
        enemyHp: 1000,
        defense: 10,
        areaCrit: false,
        waves: 1,
        turns: 1,
      );
      final result = engine.estimateOrder(
        [card],
        attacks: {'hero': 1},
        transformed: {},
        synergies: [],
        raid: raid,
      );
      final monte = const MonteCarloSimulationEngine().run([card], raid, [], 1);
      expect(result.area, 10);
      expect(result.total, 60);
      expect(result.area, monte.total.area);
      expect(result.total, monte.total.damage);
    },
  );

  test('les bonus multiplicatifs sont appliqués en placement', () {
    const card = Fighter(
      'hero',
      'Héros',
      'Test',
      100,
      abilities: [
        Ability('Bonus', Trigger.active, [Effect(Kind.attack, value: .5)]),
      ],
    );
    const raid = Raid(multiplicative: true);
    final result = engine.estimateOrder(
      [card],
      attacks: {'hero': 1},
      transformed: {},
      synergies: const [Synergy('Test', 1, .5)],
      raid: raid,
    );
    expect(result.total, 67.5);
  });

  test('une brûlure à usage limité peut réussir au deuxième tour', () {
    const card = Fighter(
      'hero',
      'Héros',
      'Test',
      100,
      abilities: [
        Ability('Brûlure unique', Trigger.after, [
          Effect(
            Kind.burn,
            target: Target.enemy,
            value: .1,
            chance: .5,
            turns: 2,
          ),
        ], limit: 1),
      ],
    );
    const raid = Raid(
      enemies: 1,
      enemyAttack: 0,
      enemyHp: 1000,
      waves: 1,
      turns: 3,
    );
    final result = engine.estimateOrder(
      [card],
      attacks: {'hero': 3},
      transformed: {},
      synergies: [],
      enemyHp: 1000,
      raid: raid,
    );
    final monte = const MonteCarloSimulationEngine().run(
      [card],
      raid,
      [],
      10000,
    );
    final average = const AverageSimulationEngine().run(
      [card],
      raid,
      const Averages(global: {'attacks': 3, 'duration': 2}, positions: {}),
      [],
    );
    expect(result.personal, 162.5);
    expect(average.total.status, 162.5);
    expect(monte.total.status, closeTo(162.5, 2));
  });

  test('Yamamoto donne 5 % d’ATK jusqu’à son dernier tour', () {
    const a = Fighter('a', 'A', 'Test', 100);
    const b = Fighter('b', 'B', 'Test', 150);
    final yamamoto = initialCards.firstWhere((card) => card.id == 'yamamoto');
    final options = engine.compare(
      [a, yamamoto, b],
      yamamoto.id,
      attacks: {'a': 1, yamamoto.id: 1, 'b': 2},
      transformed: {},
      synergies: [],
    );
    expect(options.map((row) => row.order.map((card) => card.id).toList()), [
      ['yamamoto', 'a', 'b'],
      ['a', 'yamamoto', 'b'],
      ['a', 'b', 'yamamoto'],
    ]);
    final selfBonus = CombatRules.hitDamage(yamamoto.attack) * .05;
    expect(options[0].collective, closeTo(selfBonus, .001));
    expect(options[1].collective, closeTo(selfBonus + 30 * .05, .001));
    expect(options[2].collective, closeTo(selfBonus + 120 * .05, .001));
  });

  test(
    'critique, transformation et synergie partagent le résultat sans double comptage',
    () {
      const card = Fighter(
        'hero',
        'Héros',
        'Test',
        100,
        averages: {'attacks': 99, 'enemies': 99},
        abilities: [
          Ability('Critique', Trigger.before, [
            Effect(Kind.critical, value: 2, chance: .20),
          ]),
          Ability('Transformation', Trigger.threshold, [
            Effect(Kind.attack, value: .50),
          ], limit: 1),
        ],
      );
      final result = engine
          .compare(
            [card],
            card.id,
            attacks: {card.id: 4},
            transformed: {card.id: .5},
            synergies: const [Synergy('Test', 1, .10)],
          )
          .single;
      expect(result.base, 120);
      expect(result.personal, closeTo(60, .001));
      expect(result.collective, closeTo(14.4, .001));
      expect(result.total, closeTo(194.4, .001));
    },
  );

  test(
    'Toshiro touche quatre cibles secondaires à 20 % en première position',
    () {
      final toshiro = initialCards.first;
      final lineup = [toshiro, ...initialCards.skip(1).take(4)];
      final options = engine.compare(
        lineup,
        toshiro.id,
        attacks: {toshiro.id: 1},
        transformed: {},
        synergies: [],
      );
      // Retirer l’aura du calcul de référence permet de contrôler le coefficient de zone.
      final withoutAura = [
        toshiro,
        ...initialCards
            .where((card) => card.id != 'toshiro' && !engine.hasTimedAura(card))
            .take(4),
      ];
      final pureZone = engine.compare(
        withoutAura,
        toshiro.id,
        attacks: {toshiro.id: 1},
        transformed: {},
        synergies: [],
      );
      for (final (position, row) in pureZone.indexed) {
        expect(
          row.area,
          closeTo(toshiro.attack * .30 * .20 * (4 - position), .00001),
        );
      }
      expect(options.first.area, greaterThan(pureZone.first.area));
      expect(options.first.total, greaterThan(options[1].total));
    },
  );

  test('la recommandation compare les 120 ordres et conserve le meilleur', () {
    final aura = initialCards.firstWhere(engine.hasTimedAura);
    final toshiro = initialCards.first;
    final lineup = [
      aura,
      ...initialCards.where((card) => card != aura && card != toshiro).take(3),
      toshiro,
    ];
    final recommended = engine.bestOrder(
      lineup,
      attacks: {
        for (final fighter in lineup)
          fighter.id: fighter == aura ? 0 : (fighter == toshiro ? 4 : 1),
      },
      transformed: {},
      synergies: [],
    );
    expect(recommended.evaluated, 120);
    expect(recommended.best.order.first.id, toshiro.id);
    expect(recommended.best.order.last.id, aura.id);
    expect(recommended.tied, 6);

    final tied = engine.bestOrder(
      lineup,
      attacks: {},
      transformed: {},
      synergies: [],
    );
    expect(tied.tied, 120);
    expect(tied.best.order, lineup);
  });

  test(
    'la sauvegarde historique migre uniquement l’ancienne zone de Toshiro',
    () {
      final snapshot = const Library().toJson();
      final cards = snapshot['cards'] as List;
      final area =
          ((cards.first['abilities'] as List).last['effects'] as List).single
              as Json;
      area['value'] = .16;
      snapshot['version'] = 1;
      double readArea() => Library.parse(
        jsonEncode(snapshot),
      ).cards.first.abilities.last.effects.single.value;
      expect(readArea(), .20);
      area['value'] = .25;
      expect(readArea(), .25);
      snapshot['version'] = 2;
      area['value'] = .16;
      expect(readArea(), .16);
    },
  );

  test(
    'les paliers communs fonctionnent dans tout univers et ne se cumulent pas',
    () {
      List<Fighter> fighters(String world, int count) => [
        for (var i = 0; i < count; i++)
          Fighter('$world-$i', '$world $i', world, 100),
      ];
      for (final world in ['Bleach', 'Berserk', 'One Piece']) {
        for (final (count, bonus) in [(2, .01), (3, .03), (4, .05), (5, .08)]) {
          final active = activeSynergies(
            fighters(world, count),
            initialSynergies,
          ).single;
          expect(active.world, world);
          expect(active.attack, bonus);
        }
      }
      final mixed = [...fighters('Bleach', 2), ...fighters('Berserk', 3)];
      final active = activeSynergies(mixed, initialSynergies).single;
      expect(active.world, 'Berserk');
      expect(active.attack, .03);
      final result = engine
          .compare(
            mixed,
            mixed.first.id,
            attacks: {for (final card in mixed) card.id: 1},
            transformed: {},
            synergies: initialSynergies,
          )
          .first;
      expect(result.total, closeTo(154.5, .00001));
    },
  );

  test('les anciennes sauvegardes reçoivent les nouveaux paliers communs', () {
    final snapshot = const Library().toJson()
      ..['version'] = 2
      ..['synergies'] = [
        const Synergy('Berserk', 4, .06).toJson(),
        const Synergy('Bleach', 4, .05).toJson(),
        const Synergy('Bleach', 5, .08).toJson(),
      ];
    final rules = Library.parse(jsonEncode(snapshot)).synergies;
    expect(rules.every((rule) => rule.appliesToAllWorlds), isTrue);
    expect(rules.map((rule) => (rule.slots, rule.attack)), [
      (2, .01),
      (3, .03),
      (4, .05),
      (5, .08),
    ]);
  });

  test('sans effet dépendant de la position, les ordres restent à égalité', () {
    const lineup = [
      Fighter('a', 'A', 'Test', 100),
      Fighter('b', 'B', 'Test', 200),
    ];
    final options = engine.compare(
      lineup,
      'a',
      attacks: {'a': 1, 'b': 2},
      transformed: {},
      synergies: const [Synergy('Test', 2, .10)],
    );
    expect(
      options.map((result) => result.total),
      everyElement(closeTo(165, .001)),
    );
  });
}
