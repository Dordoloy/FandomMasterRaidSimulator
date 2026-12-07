import 'dart:convert';

import 'package:fandomaster_raid_simulator/data/initial.dart';
import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:fandomaster_raid_simulator/domain/placement.dart';
import 'package:fandomaster_raid_simulator/domain/recommendation.dart';
import 'package:fandomaster_raid_simulator/domain/simulation.dart';
import 'package:flutter_test/flutter_test.dart';

const attack = Ability('ATK personnelle', Trigger.active, [
  Effect(Kind.attack, value: .10),
]);
const item = LoadoutBonus('item', 'Objet de test', [
  Ability('ATK de l’objet', Trigger.active, [Effect(Kind.attack, value: .20)]),
]);
const location = LoadoutBonus('location', 'Lieu de test', [
  Ability('ATK du lieu', Trigger.active, [Effect(Kind.attack, value: .15)]),
  Ability('Bouclier du lieu', Trigger.combat, [
    Effect(Kind.shield, value: .25, basis: Basis.health),
  ]),
]);
const holder = Fighter('a', 'A', 'Test', 100, abilities: [attack]);
const ally = Fighter('b', 'B', 'Test', 100);
const library = Library(
  cards: [holder, ally],
  items: [item],
  locations: [location],
  teams: [],
);

void main() {
  test(
    'le lieu applique ses bonus uniquement aux cartes de l’univers choisi',
    () {
      const venue = LoadoutBonus(
        'venue',
        'Lieu',
        [
          Ability('Bouclier', Trigger.combat, [Effect(Kind.shield, value: .1)]),
        ],
        locationBonusWorld: 'Bleach',
        locationBonusAttack: .10,
        locationBonusHp: .20,
      );
      const matching = Fighter('a', 'A', ' bleach ', 100, hp: 200);
      const other = Fighter('b', 'B', 'Naruto', 100, hp: 200);
      final buffed = venue.applyTo(matching);
      final unchanged = venue.applyTo(other);
      expect(buffed.attack, closeTo(110, 1e-9));
      expect(buffed.maxHp, 240);
      expect(unchanged.attack, 100);
      expect(unchanged.maxHp, 200);
      expect(buffed.abilities, venue.abilities);
      expect(unchanged.abilities, venue.abilities);
      final restored = LoadoutBonus.fromJson(venue.toJson());
      expect(restored.locationBonusWorld, 'Bleach');
      expect(restored.locationBonusAttack, .1);
      expect(restored.locationBonusHp, .2);
    },
  );
  test('le bonus d’univers s’applique au porteur correspondant', () {
    const item = LoadoutBonus(
      'x',
      'Objet',
      [],
      world: 'Bleach',
      worldAttack: .04,
    );
    const same = Fighter('same', 'A', ' bleach ', 100);
    const different = Fighter('different', 'B', 'Naruto', 100);
    final matched = item.applyTo(same);
    final unmatched = item.applyTo(different);
    expect(matched.abilities.single.effects.single.value, .04);
    expect(unmatched.abilities, isEmpty);
    final matchingDamage = const PlacementEngine()
        .estimateOrder(
          [matched],
          attacks: {'same': 1},
          transformed: {},
          synergies: [],
        )
        .total;
    final otherDamage = const PlacementEngine()
        .estimateOrder(
          [unmatched],
          attacks: {'different': 1},
          transformed: {},
          synergies: [],
        )
        .total;
    expect(matchingDamage, closeTo(31.2, .0001));
    expect(otherDamage, 30);
    final restored = LoadoutBonus.fromJson(item.toJson());
    expect(restored.world, 'Bleach');
    expect(restored.worldAttack, .04);
  });

  test('une ancienne sauvegarde ajoute le bonus d’univers aux objets', () {
    final json = const Library().toJson();
    json['items'] = [
      const LoadoutBonus('old', 'Ancien', [], world: 'Bleach').toJson(),
    ];
    final restored = Library.fromJson(json).items.single;
    expect(restored.worldAttack, .04);
  });
  test(
    'les objets et le lieu de départ appliquent les bonus au bon porteur',
    () {
      const defaults = Library();
      const bleach = Fighter('bleach', 'Bleach', 'Bleach', 100, hp: 1000);
      const other = Fighter('other', 'Autre', 'Test', 100, hp: 1000);
      final lineup = defaults.combatLineup(
        [bleach, other],
        locationId: 'sokyoku-hill',
        itemIds: {'bleach': 'hogyoku'},
      );
      expect(defaults.items, hasLength(5));
      expect(defaults.items.every((item) => !item.owned), isTrue);
      expect(lineup.first.attack, 88);
      expect(lineup.first.maxHp, 940);
      expect(
        lineup.first.abilities.where((a) => a.name == 'Bonus Bleach'),
        hasLength(2),
      );
      expect(lineup.last.abilities.map((ability) => ability.name), [
        'Bouclier de départ',
      ]);
      final attacks = const OwnedTeamOptimizer().estimateAttacks(
        lineup,
        const Raid(enemyAttack: 100),
      );
      expect(attacks['bleach']!.openingShield, 37.6);
      expect(attacks['other']!.openingShield, 40);
    },
  );

  test('les deux lames infligent deux coups de 51 % avec défense par coup', () {
    final blades = initialItems.singleWhere(
      (item) => item.id == 'tengen-blades',
    );
    // Exclude the probabilistic critical hit to isolate the two strikes.
    final fighter = blades
        .copy(abilities: [blades.abilities.first])
        .applyTo(ally);
    const raid = Raid(
      enemyAttack: 0,
      enemyHp: 1000,
      defense: 10,
      enemies: 1,
      turns: 1,
      waves: 1,
    );
    final result = const MonteCarloSimulationEngine().run(
      [fighter],
      raid,
      [],
      1,
    );
    expect(result.total.direct, closeTo(10.6, .0001));
    expect(result.total.attacks, 1);
    final placement = const PlacementEngine().estimateOrder(
      [fighter],
      attacks: {'b': 1},
      transformed: {},
      synergies: [],
    );
    expect(placement.total, closeTo(30.6, .0001));
  });

  test('les doubles lames donnent deux chances de geler ou de brûler', () {
    final blades = initialItems.singleWhere(
      (item) => item.id == 'tengen-blades',
    );
    const freezer = Fighter(
      'ice',
      'Glace',
      'Test',
      100,
      abilities: [
        Ability('Gel', Trigger.after, [
          Effect(Kind.freeze, chance: .29, turns: 1, target: Target.enemy),
        ]),
      ],
    );
    final equipped = blades.applyTo(freezer);
    expect(
      CombatRules.actionProcs(equipped.abilities, Trigger.after, .29).chance,
      closeTo(.4959, .000001),
    );
    expect(
      CombatRules.actionProcs(equipped.abilities, Trigger.after, .5).chance,
      .75,
    );
    const optimizer = OwnedTeamOptimizer();
    const raid = Raid(enemyAttack: 100, enemyHp: 1e12);
    expect(
      optimizer.estimateAttacks([freezer], raid)['ice']!.attacks,
      closeTo(4 / .71, .000001),
    );
    expect(
      optimizer.estimateAttacks([equipped], raid)['ice']!.attacks,
      closeTo(4 / (.71 * .71), .000001),
    );
  });

  test(
    'la recherche valorise les déclenchements supplémentaires de brûlure',
    () {
      final blades = initialItems
          .singleWhere((item) => item.id == 'tengen-blades')
          .copy(owned: true);
      const burner = Fighter(
        'burner',
        'Brûlure',
        'Test',
        100,
        owned: true,
        abilities: [
          Ability('Brûlure', Trigger.after, [
            Effect(
              Kind.burn,
              target: Target.enemy,
              chance: .5,
              value: .08,
              turns: 2,
            ),
          ]),
        ],
      );
      final cards = [
        burner,
        for (var i = 0; i < 4; i++)
          Fighter('other-$i', 'Autre $i', 'Test', 150, hp: 100, owned: true),
      ];
      const raid = Raid(enemyAttack: 100, enemyHp: 1000);
      final result = const OwnedTeamOptimizer().recommend(
        cards,
        raid,
        [],
        items: [blades],
      )!;
      expect(result.itemIds, {'burner': 'tengen-blades'});
      final score = const PlacementEngine().estimateOrder(
        [blades.applyTo(burner)],
        attacks: {'burner': 4},
        transformed: {},
        synergies: [],
        enemyHp: 1000,
      );
      expect(
        score.total,
        closeTo(4 * 30 * 1.02 * 1.024 + (.75 + 3 * .9375) * 80, .000001),
      );
    },
  );

  test('le Hōgyoku évolue même si le porteur vient de se transformer', () {
    const fighter = Fighter(
      'hero',
      'Héros',
      'Test',
      100,
      hp: 1000,
      abilities: [
        Ability(
          'Transformation',
          Trigger.threshold,
          [
            Effect(Kind.transform),
            Effect(Kind.heal, value: .1, basis: Basis.health),
            Effect(Kind.attack, value: .5, persistent: true),
          ],
          threshold: .5,
          limit: 1,
        ),
      ],
    );
    final equipped = initialItems
        .singleWhere((item) => item.id == 'hogyoku')
        .applyTo(fighter);
    const raid = Raid(
      enemyAttack: 2100,
      enemyHp: 1000,
      enemies: 1,
      turns: 2,
      waves: 1,
    );
    final result = const MonteCarloSimulationEngine().run(
      [equipped],
      raid,
      [],
      1,
      trace: true,
    );
    expect(result.total.heals, closeTo(940 * .33, .0001));
    expect(result.total.avoided, closeTo(31.5, .0001));
    expect(result.total.direct, closeTo(88 * .3 * (1 + 1.78), .0001));
    expect(
      result.log.where((event) => event.message == 'Héros · Évolution'),
      hasLength(1),
    );
  });

  test('les Potara exigent un autre allié vivant du même univers', () {
    final potara = initialItems.singleWhere((item) => item.id == 'potara');
    final equipped = potara.applyTo(
      const Fighter('a', 'Porteur', 'Test', 100, hp: 1000),
    );
    const raid = Raid(
      enemyAttack: 100,
      enemyHp: 1000,
      enemies: 1,
      turns: 2,
      waves: 1,
    );
    const duel = MonteCarloSimulationEngine();
    final withAlly = duel.run([equipped, ally], raid, [], 1);
    final inReserve = duel.run([ally, equipped], raid, [], 1);
    final alone = duel.run([equipped], raid, [], 1);
    expect(withAlly.total.heals, closeTo(1.94, .0001));
    expect(withAlly.total.direct, closeTo(61.8, .0001));
    expect(inReserve.cards[equipped.id]!.attacks, 0);
    expect(inReserve.cards[equipped.id]!.heals, closeTo(.2, .0001));
    expect(inReserve.total.direct, closeTo(61.8, .0001));
    expect(alone.total.heals, 0);
    expect(alone.total.direct, 60);

    const placement = PlacementEngine();
    final attacks = {'a': 2.0, 'b': 1.0};
    final first = placement.estimateOrder(
      [equipped, ally],
      attacks: attacks,
      transformed: {},
      synergies: [],
    );
    final last = placement.estimateOrder(
      [ally, equipped],
      attacks: attacks,
      transformed: {},
      synergies: [],
    );
    expect(first.total, closeTo(91.8, .000001));
    expect(last.total, closeTo(90.9, .0001));

    final afterDeath = duel.run(
      [equipped, ally, const Fighter('c', 'C', 'Test', 100)],
      const Raid(
        enemyAttack: 4000,
        enemyHp: 1000,
        enemies: 1,
        turns: 2,
        waves: 1,
        auraPersists: true,
      ),
      [],
      1,
    );
    expect(afterDeath.total.direct, closeTo(60.9, .0001));
  });

  test(
    'une sauvegarde v7 met à jour les Potara et conserve leur attribution',
    () {
      final library = const Library();
      final potara = library.item('potara')!.copy(owned: true);
      final old =
          library
              .copy(
                items: [
                  potara.copy(
                    abilities: [
                      ...potara.abilities.take(1),
                      Ability.fromJson({
                        ...potara.abilities.last.toJson(),
                        'trigger': Trigger.active.name,
                        'presence': Presence.field.name,
                      }),
                    ],
                  ),
                ],
                teams: [
                  library.teams.first.withItems({'toshiro': potara.id}),
                ],
              )
              .toJson()
            ..['version'] = 7;
      final restored = Library.parse(jsonEncode(old));
      final item = restored.item('potara')!;
      expect(item.owned, isTrue);
      expect(item.abilities.last.trigger, Trigger.alive);
      expect(item.abilities.last.presence, Presence.team);
      expect(restored.teams.single.itemIds, {'toshiro': 'potara'});
    },
  );

  test('Enma augmente l’ATK uniquement sous la moitié des PV', () {
    final enma = initialItems.singleWhere((item) => item.id == 'enma');
    const fighter = Fighter('zoro', 'Zoro', 'One Piece', 100, hp: 100);
    final equipped = enma
        .copy(abilities: [enma.abilities.first])
        .applyTo(fighter);
    const raid = Raid(
      enemyAttack: 200,
      enemyHp: 1000,
      enemies: 1,
      turns: 2,
      waves: 1,
    );
    final result = const MonteCarloSimulationEngine().run(
      [equipped],
      raid,
      [],
      1,
    );
    expect(equipped.maxHp, 94);
    expect(result.total.direct, closeTo(31.2 + 35.7, .0001));
  });

  test('Hyōrinmaru réduit la probabilité de perdre son tour', () {
    final sword = initialItems.singleWhere((item) => item.id == 'hyorinmaru');
    final equipped = sword
        .copy(abilities: [sword.abilities.last])
        .applyTo(ally);
    const raid = Raid(
      enemyAttack: 0,
      enemyHp: 1000,
      enemies: 1,
      turns: 1,
      waves: 1,
      abilities: [
        Ability('Étourdissement', Trigger.turn, [
          Effect(Kind.stun, target: Target.enemy, turns: 1),
        ]),
      ],
    );
    const monte = MonteCarloSimulationEngine();
    expect(monte.run([ally], raid, [], 1).total.attacks, 0);
    expect(
      monte.run([equipped], raid, [], 3000).total.attacks,
      closeTo(.07, .015),
    );
    const optimizer = OwnedTeamOptimizer();
    final estimate = optimizer.estimateAttacks([equipped], raid)['b']!;
    expect(
      estimate.attacks,
      closeTo(.07 * OwnedTeamOptimizer.maxAttacks, .0001),
    );
    expect(estimate.withoutAbilities, 0);
  });

  test('la recherche attribue un objet possédé à son meilleur porteur', () {
    const badge = LoadoutBonus(
      'badge',
      'Insigne',
      [],
      owned: true,
      world: 'Bleach',
      worldAttack: .5,
    );
    const unavailable = LoadoutBonus(
      'unavailable',
      'Objet non possédé',
      [],
      world: 'Bleach',
      worldAttack: 10,
    );
    final cards = [
      for (var i = 0; i < 4; i++)
        Fighter('other-$i', 'Autre $i', 'Test', 150, owned: true),
      const Fighter('bleach', 'Bleach', 'Bleach', 100, owned: true),
    ];
    final result = const OwnedTeamOptimizer().recommend(
      cards,
      const Raid(enemyAttack: 100),
      [],
      items: [badge, unavailable],
    )!;
    expect(result.exhaustive, isTrue);
    expect(result.itemIds, {'bleach': 'badge'});
    expect(result.evaluated, 120 * 6);
  });

  test(
    'l’objet complète un seul porteur et le lieu ajoute ses capacités à chaque carte',
    () {
      final order = library.combatLineup(
        library.cards,
        locationId: location.id,
        itemIds: {holder.id: item.id},
      );
      expect(order.first.abilities, [
        attack,
        ...item.abilities,
        ...location.abilities,
      ]);
      expect(order.last.abilities, location.abilities);
      expect(library.cards.first.abilities, [attack]);

      final damage = const PlacementEngine().estimateOrder(
        order,
        attacks: {'a': 1, 'b': 1},
        transformed: {},
        synergies: [],
      );
      expect(damage.total, closeTo(78, .0001));

      final result = const MonteCarloSimulationEngine().run(
        order,
        const Raid(
          enemyAttack: 0,
          enemyHp: 1000,
          enemies: 1,
          turns: 1,
          waves: 1,
        ),
        [],
        1,
      );
      expect(result.total.direct, closeTo(43.5, .0001));
    },
  );

  test(
    'une capacité protectrice du lieu augmente l’estimation de survie de l’équipe',
    () {
      const optimizer = OwnedTeamOptimizer();
      const raid = Raid(enemyAttack: 100);
      final reference = optimizer.estimateAttacks(
        library.combatLineup(library.cards),
        raid,
      );
      final protected = optimizer.estimateAttacks(
        library.combatLineup(library.cards, locationId: location.id),
        raid,
      );
      for (final card in library.cards) {
        expect(
          protected[card.id]!.attacks / reference[card.id]!.attacks,
          closeTo(1.25, .0001),
        );
      }
    },
  );

  test('les sauvegardes conservent le catalogue et les deux emplacements', () {
    final initial = const Library();
    final decorated = initial.copy(
      items: [item],
      locations: [location],
      teams: [
        initial.teams.first.withLocation(location.id).withItems({
          initial.cards.first.id: item.id,
        }),
        initial.teams.last,
      ],
    );
    final restored = Library.parse(decorated.export());
    expect(restored.export(), decorated.export());
    expect(
      restored.combatTeam(restored.teams.first).first.abilities.length,
      initial.cards.first.abilities.length +
          item.abilities.length +
          location.abilities.length,
    );
    expect(restored.teams.first.itemIds, {initial.cards.first.id: item.id});
    final other = restored
        .combatTeam(restored.teams.last)
        .firstWhere((card) => card.id == initial.cards.first.id);
    expect(other.abilities.length, initial.cards.first.abilities.length);

    final old = initial.toJson()
      ..['version'] = 4
      ..remove('items')
      ..remove('locations');
    final previous = Library.parse(jsonEncode(old));
    expect(previous.items, hasLength(5));
    expect(previous.locations, hasLength(1));
    expect(previous.teams.every((team) => team.itemIds.isEmpty), isTrue);
    expect(previous.teams.every((team) => team.locationId == null), isTrue);
  });
  test(
    'les anciens objets équipés sont rattachés aux équipes qui utilisent le personnage',
    () {
      final initial = const Library(items: [item]);
      final old = initial.toJson()..['version'] = 5;
      final cards = old['cards'] as List;
      (cards.first as Json)['itemId'] = item.id;
      final restored = Library.parse(jsonEncode(old));
      final id = initial.cards.first.id;
      expect(
        restored.teams.every((team) => team.itemIds[id] == item.id),
        isTrue,
      );
      expect(restored.cards.first.toJson().containsKey('itemId'), isFalse);
    },
  );
}
