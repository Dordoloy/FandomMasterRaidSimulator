import 'package:fandomaster_raid_simulator/data/initial.dart';
import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:fandomaster_raid_simulator/domain/placement.dart';
import 'package:fandomaster_raid_simulator/domain/recommendation.dart';
import 'package:fandomaster_raid_simulator/domain/simulation.dart';
import 'package:flutter_test/flutter_test.dart';

const optimizer = OwnedTeamOptimizer();

void main() {
  test('l’équipe alternative privilégie les personnages différents', () {
    final cards = List.generate(
      10,
      (i) => Fighter('$i', 'Carte $i', 'Test', 100 + i.toDouble(), owned: true),
    );
    final results = optimizer.recommendTeams(
      cards,
      const Raid(),
      [],
      limit: 3,
      includeAlternative: true,
    );
    expect(results, hasLength(4));
    final bestIds = results.first.placement.order
        .map((card) => card.id)
        .toSet();
    expect(
      results.last.placement.order.where((card) => bestIds.contains(card.id)),
      isEmpty,
    );
    expect(
      optimizer.recommendTeams(
        cards.take(5).toList(),
        const Raid(),
        [],
        limit: 3,
        includeAlternative: true,
      ),
      hasLength(1),
    );
  });

  test('classe jusqu’à trois compositions distinctes', () {
    final cards = List.generate(
      6,
      (i) => Fighter('$i', 'Carte $i', 'Test', 100 + i.toDouble(), owned: true),
    );
    final results = optimizer.recommendTeams(cards, const Raid(), [], limit: 3);
    expect(results, hasLength(3));
    final compositions = results.map((result) {
      final ids = result.placement.order.map((card) => card.id).toList()
        ..sort();
      return ids.join(',');
    }).toSet();
    expect(compositions, hasLength(3));
    expect(
      results.first.placement.total,
      optimizer.recommend(cards, const Raid(), [])!.placement.total,
    );
    for (var i = 1; i < results.length; i++) {
      expect(
        PlacementEngine.compareEstimates(
          results[i - 1].placement,
          results[i].placement,
        ),
        lessThanOrEqualTo(0),
      );
    }
    expect(
      optimizer.recommendTeams(
        cards.take(5).toList(),
        const Raid(),
        [],
        limit: 3,
      ),
      hasLength(1),
    );
  });

  test('la précision accrue explore davantage de compositions', () {
    final cards = List.generate(
      9,
      (i) => Fighter('$i', 'Carte $i', 'Test', 100 + i.toDouble(), owned: true),
    );
    final standard = optimizer.recommend(cards, const Raid(), [])!;
    final precise = optimizer.recommend(
      cards,
      const Raid(),
      [],
      highPrecision: true,
    )!;
    expect(standard.exhaustive, isFalse);
    expect(precise.exhaustive, isFalse);
    expect(precise.evaluated, greaterThan(standard.evaluated));
  });

  test(
    'initiative adverse et initiative copiée déterminent le premier coup',
    () {
      const initiative = Ability('Initiative', Trigger.active, [
        Effect(Kind.initiative),
      ]);
      const fighter = Fighter('a', 'A', 'Test', 100, hp: 10);
      const copying = Fighter(
        'b',
        'B',
        'Test',
        100,
        hp: 10,
        abilities: [
          Ability('Copie', Trigger.entry, [
            Effect(Kind.copyOpponent),
          ], limit: 1),
        ],
      );
      const enemy = Raid(
        enemyAttack: 100,
        enemyFirst: false,
        abilities: [initiative],
      );
      expect(optimizer.estimateAttacks([fighter], enemy)['a']!.attacks, 0);
      expect(optimizer.estimateAttacks([copying], enemy)['b']!.attacks, 1);
    },
  );

  test('le vol de vie utilise les dégâts de la capacité adverse copiée', () {
    const copy = Ability('Copie', Trigger.entry, [
      Effect(Kind.copyOpponent),
    ], limit: 1);
    const steal = Ability('Vol', Trigger.active, [
      Effect(Kind.lifeSteal, value: .35),
    ]);
    const fighter = Fighter(
      'a',
      'A',
      'Test',
      100,
      hp: 100,
      abilities: [copy, steal],
    );
    const enemy = Raid(
      enemyHp: 1000,
      enemyAttack: 100,
      abilities: [
        Ability('Critique', Trigger.before, [Effect(Kind.critical, value: 2)]),
      ],
    );
    const plain = Fighter('b', 'B', 'Test', 100, hp: 100, abilities: [steal]);
    expect(
      optimizer.estimateAttacks([fighter], enemy)['a']!.attacks,
      greaterThan(optimizer.estimateAttacks([plain], enemy)['b']!.attacks),
    );
  });
  test('le vol de vie prolonge la survie selon les dégâts après défense', () {
    const fighter = Fighter('a', 'A', 'Test', 100, hp: 100);
    const withSteal = Fighter(
      'b',
      'B',
      'Test',
      100,
      hp: 100,
      abilities: [
        Ability('Vol de vie', Trigger.active, [
          Effect(Kind.lifeSteal, value: .35),
        ]),
      ],
    );
    const raid = Raid(enemyHp: 1000, enemyAttack: 100);
    final normal = optimizer.estimateAttacks([fighter], raid)['a']!;
    final healed = optimizer.estimateAttacks([withSteal], raid)['b']!;
    expect(healed.attacks, greaterThan(normal.attacks));
    const defended = Raid(enemyHp: 1000, enemyAttack: 100, defense: 30);
    expect(
      optimizer.estimateAttacks([withSteal], defended)['b']!.attacks,
      normal.attacks,
    );
  });
  test('avec équipement la zone ouvre et Kisuke soigne Yhwach en réserve', () {
    const raid = Raid();
    final cards = initialCards.map((card) => card.withOwnership(true)).toList();
    final items = initialItems.map((item) => item.copy(owned: true)).toList();
    for (final location in [null, initialLocations.single]) {
      final result = optimizer.recommend(
        cards,
        raid,
        initialSynergies,
        referenceMultiplier: 1.25,
        items: items,
        location: location,
        fillEquipment: true,
      )!;
      final order = result.placement.order;
      final ids = order.map((card) => card.id).toList();
      expect(result.itemIds, hasLength(5));
      expect(result.itemIds['kisuke'], 'potara');
      expect(result.evaluated, greaterThanOrEqualTo(14400));
      final toshiro = ids.indexOf('toshiro');
      final kisuke = ids.indexOf('kisuke');
      final yhwach = ids.indexOf('yhwach');
      final ichigo = ids.indexOf('ichigo');
      expect(toshiro, isNonNegative);
      expect(yhwach, greaterThan(toshiro));
      expect(ichigo, greaterThan(toshiro));
      expect(kisuke, greaterThan(yhwach));
      expect(result.attacks['yhwach']!.reserveHealing, greaterThan(0));

      final swapped = [...order]
        ..[kisuke] = order[yhwach]
        ..[yhwach] = order[kisuke];
      final forecast = optimizer.estimateAttacks(
        swapped,
        raid,
        enemyAttack: result.enemyAttack,
        synergies: initialSynergies,
      );
      expect(forecast['yhwach']!.reserveHealing, 0);
    }
  });

  test(
    'cinq cartes et cinq objets requis donnent 14 400 combinaisons exactes',
    () {
      final team = {'toshiro', 'yamamoto', 'ichigo', 'yhwach', 'kisuke'};
      final result = optimizer.recommend(
        [
          for (final card in initialCards)
            if (team.contains(card.id)) card.withOwnership(true),
        ],
        const Raid(),
        initialSynergies,
        items: initialItems.map((item) => item.copy(owned: true)).toList(),
        location: initialLocations.single,
        fillEquipment: true,
      )!;
      expect(result.exhaustive, isTrue);
      expect(result.evaluated, 14400);
      expect(result.itemIds['kisuke'], 'potara');
    },
  );

  test(
    'les Potara peuvent aller à une autre carte si le soigneur est seul de son univers',
    () {
      final kisuke = initialCards.firstWhere((card) => card.id == 'kisuke');
      final cards = [
        for (final card in initialCards.take(4)) card.withOwnership(true),
        Fighter(
          'healer',
          'Soigneur',
          'Autre',
          100,
          abilities: kisuke.abilities,
          owned: true,
        ),
      ];
      final potara = initialItems.singleWhere((item) => item.id == 'potara');
      final result = optimizer.recommend(
        cards,
        const Raid(),
        initialSynergies,
        items: [potara.copy(owned: true)],
        fillEquipment: true,
      )!;
      expect(result.itemIds.values, ['potara']);
      expect(result.itemIds.containsKey('healer'), isFalse);
    },
  );

  test('à dégâts égaux le soin réellement reçu départage les deux ordres', () {
    const healer = Fighter(
      'healer',
      'Soigneur',
      'Test',
      100,
      hp: 100,
      owned: true,
      abilities: [
        Ability('Soin', Trigger.turn, [
          Effect(
            Kind.heal,
            target: Target.injured,
            basis: Basis.attack,
            value: .04,
          ),
        ]),
      ],
    );
    const recipient = Fighter(
      'recipient',
      'Allié',
      'Test',
      100,
      hp: 100,
      owned: true,
    );
    final front = [
      for (var i = 0; i < 3; i++)
        Fighter('front-$i', 'Carte $i', 'Test', 100, hp: 100, owned: true),
    ];
    final current = [...front, healer, recipient];
    const raid = Raid(enemyAttack: 100);
    const synergies = [Synergy.allWorlds(5, .25)];
    final ahead = optimizer.estimateAttacks(
      current,
      raid,
      synergies: synergies,
    );
    final behind = optimizer.estimateAttacks(
      [...front, recipient, healer],
      raid,
      synergies: synergies,
    );
    expect(behind['recipient']!.attacks, ahead['recipient']!.attacks);
    expect(ahead['recipient']!.reserveHealing, 0);
    expect(behind['recipient']!.reserveHealing, 15);
    expect(behind['healer']!.reserveHealing, 0);

    final result = optimizer.recommend(
      current,
      raid,
      synergies,
      currentOrder: current.map((card) => card.id).toList(),
    )!;
    expect(result.placement.order.last.id, healer.id);
  });

  test(
    'les bonus sous un seuil ne comptent que sur les attaques concernées',
    () {
      const lowHealth = Ability('Seuil', Trigger.lowHealth, [
        Effect(Kind.attack, value: .5),
      ], threshold: .5);
      const evolution = Ability(
        'Évolution',
        Trigger.evolution,
        [Effect(Kind.attack, value: .28, persistent: true)],
        threshold: .4,
        limit: 1,
      );
      const cards = [
        Fighter(
          'a',
          'A',
          'Test',
          100,
          hp: 100,
          abilities: [lowHealth, evolution],
        ),
      ];

      PlacementEstimate estimate(Raid raid, AttackEstimate forecast) =>
          const PlacementEngine().estimateOrder(
            cards,
            attacks: {'a': forecast.attacks},
            transformed: {},
            synergies: [],
            thresholdUptimes: {'a': forecast.thresholdUptimes},
            raid: raid,
          );

      const lethalRaid = Raid(enemyAttack: 500);
      final lethal = optimizer.estimateAttacks(cards, lethalRaid)['a']!;
      expect(lethal.attacks, 1);
      expect(lethal.thresholdUptimes, {lowHealth: 0, evolution: 0});
      expect(estimate(lethalRaid, lethal).total, closeTo(30, 1e-9));

      const raid = Raid(enemyAttack: 100);
      final forecast = optimizer.estimateAttacks(cards, raid)['a']!;
      expect(forecast.attacks, 4);
      expect(forecast.thresholdUptimes, {lowHealth: .5, evolution: .25});
      expect(estimate(raid, forecast).total, closeTo(158.4, 1e-9));
    },
  );

  test(
    'la durée du bonus d’évolution inclut les attaques après résurrection',
    () {
      const evolution = Ability(
        'Évolution',
        Trigger.evolution,
        [Effect(Kind.attack, value: .5, persistent: true)],
        threshold: .5,
        limit: 1,
      );
      const revival = Ability('Résurrection', Trigger.death, [
        Effect(Kind.revive, value: .5),
      ], limit: 1);
      const cards = [
        Fighter(
          'a',
          'A',
          'Test',
          100,
          hp: 100,
          abilities: [evolution, revival],
        ),
      ];
      final forecast = optimizer.estimateAttacks(
        cards,
        const Raid(enemyAttack: 100),
      )['a']!;
      expect(forecast.attacks, 6);
      expect(forecast.thresholdUptimes[evolution], closeTo(4 / 6, 1e-9));
    },
  );

  test('la recommandation respecte le nombre d’exemplaires', () {
    final cards = [
      for (var i = 0; i < 5; i++)
        Fighter('copy-$i', 'Carte $i', 'Test', 100, hp: 100, owned: true),
    ];
    const item = LoadoutBonus(
      'copies',
      'Objet',
      [],
      quantity: 3,
      attackModifier: .5,
    );
    final result = optimizer.recommend(
      cards,
      const Raid(enemyAttack: 100),
      [],
      items: [item],
      fillEquipment: true,
    )!;
    expect(result.itemIds.values.where((id) => id == 'copies'), hasLength(3));
  });

  test(
    'le lieu permet de remplir tous les emplacements avec les objets possédés',
    () {
      final cards = [
        for (var i = 0; i < 5; i++)
          Fighter('card-$i', 'Carte $i', 'Test', 100, hp: 100, owned: true),
      ];
      const items = [
        LoadoutBonus('penalty', 'Malus', [], attackModifier: -.5, owned: true),
        LoadoutBonus('unowned', 'Non possédé', [], attackModifier: 10),
      ];
      const location = LoadoutBonus(
        'location',
        'Lieu',
        [],
        world: 'Test',
        worldAttack: .04,
      );
      const raid = Raid(enemyAttack: 100);

      final free = optimizer.recommend(
        cards,
        raid,
        [],
        items: items,
        location: location,
      )!;
      final filled = optimizer.recommend(
        cards,
        raid,
        [],
        currentOrder: cards.map((card) => card.id).toList(),
        items: items,
        location: location,
        fillEquipment: true,
      )!;
      expect(free.itemIds, isEmpty);
      expect(filled.itemIds.values, ['penalty']);
      expect(filled.placement.total, lessThan(free.placement.total));
    },
  );

  test(
    'le statut possédé est sauvegardé et une carte ancienne est non cochée',
    () {
      final card = Fighter.fromJson(
        const Fighter('a', 'A', 'Test', 100).toJson()..remove('owned'),
      );
      expect(card.owned, isFalse);
      final library = Library(
        cards: [card.withOwnership(true)],
        teams: const [],
      );
      expect(Library.parse(library.export()).cards.single.owned, isTrue);
    },
  );

  test('une meilleure survie peut compenser une ATK inférieure', () {
    const tank = Fighter(
      'tank',
      'Tank',
      'Test',
      80,
      hp: 100,
      owned: true,
      abilities: [
        Ability('Résistance', Trigger.active, [
          Effect(Kind.resist, value: .40),
        ]),
      ],
    );
    final cards = [
      for (var index = 0; index < 4; index++)
        Fighter(
          'strong-$index',
          'Fort $index',
          'Test',
          200,
          hp: 100,
          owned: true,
        ),
      const Fighter('fragile', 'Fragile', 'Test', 100, hp: 100, owned: true),
      tank,
      const Fighter(
        'unowned',
        'Non possédé',
        'Test',
        10000,
        hp: 100,
        owned: false,
      ),
    ];
    final result = optimizer.recommend(
      cards,
      const Raid(enemyAttack: 250 / 3),
      [],
    )!;
    expect(result.evaluated, 720);
    expect(result.exhaustive, isTrue);
    expect(result.placement.order, contains(tank));
    expect(
      result.placement.order.map((card) => card.id),
      isNot(contains('fragile')),
    );
    expect(result.placement.order.every((card) => card.owned), isTrue);
    expect(result.attacks['tank']!.attacks, 7);
    expect(result.attacks['tank']!.withoutAbilities, closeTo(4, .0001));
  });

  test('les boucliers, esquives et résurrections augmentent les attaques', () {
    const cards = [
      Fighter(
        'support',
        'Support',
        'Test',
        100,
        hp: 100,
        owned: true,
        abilities: [
          Ability('Bouclier', Trigger.combat, [
            Effect(
              Kind.shield,
              value: .25,
              basis: Basis.health,
              target: Target.allies,
            ),
          ], presence: Presence.team),
        ],
      ),
      Fighter(
        'dodge',
        'Esquive',
        'Test',
        100,
        hp: 100,
        owned: true,
        abilities: [
          Ability('Esquive', Trigger.active, [Effect(Kind.dodge, chance: .50)]),
        ],
      ),
      Fighter(
        'revive',
        'Retour',
        'Test',
        100,
        hp: 100,
        owned: true,
        abilities: [
          Ability('Retour', Trigger.death, [
            Effect(Kind.revive, value: .50),
          ], limit: 1),
        ],
      ),
      Fighter('a', 'A', 'Test', 100, hp: 100, owned: true),
      Fighter('b', 'B', 'Test', 100, hp: 100, owned: true),
    ];
    final result = optimizer.recommend(
      cards,
      const Raid(enemyAttack: 250 / 3),
      [],
    )!;
    expect(result.attacks['a']!.attacks, closeTo(5, .0001));
    expect(result.attacks['dodge']!.attacks, closeTo(10, .0001));
    expect(result.attacks['revive']!.attacks, closeTo(7, .0001));
    expect(
      optimizer.recommend(cards.take(4).toList(), const Raid(), []),
      isNull,
    );
  });

  test('les PV saisis modifient le nombre d’attaques à pression identique', () {
    const cards = [
      Fighter('a', 'A', 'Test', 100),
      Fighter('b', 'B', 'Test', 100, hp: 150),
    ];
    final result = optimizer.estimateAttacks(cards, const Raid());
    expect(result['a']!.attacks, 3);
    expect(result['b']!.attacks, 4);
  });

  test('un pourcentage choisi remplace l’ATK de référence du profil', () {
    const cards = [Fighter('a', 'A', 'Test', 100)];
    const raid = Raid(enemyAttack: 300);
    expect(OwnedTeamOptimizer.referenceEnemyAttack(cards, raid), 300);
    expect(
      OwnedTeamOptimizer.referenceEnemyAttack(cards, raid, multiplier: 1.4),
      140,
    );
  });

  test(
    'la résistance après transformation suit la part d’attaques choisie',
    () {
      const fighter = Fighter(
        'hero',
        'Héros',
        'Test',
        100,
        abilities: [
          Ability('Résistance', Trigger.active, [
            Effect(Kind.resist, value: .5),
          ], transformed: true),
        ],
      );
      const raid = Raid(enemyAttack: 100);
      expect(
        optimizer
            .estimateAttacks([fighter], raid, transformed: {'hero': 0})['hero']!
            .attacks,
        4,
      );
      expect(
        optimizer
            .estimateAttacks([fighter], raid, transformed: {'hero': 1})['hero']!
            .attacks,
        7,
      );
    },
  );

  test('le soin entre deux gels suit les tours réellement gagnés', () {
    const cards = [
      Fighter(
        'ice',
        'Glace',
        'Test',
        100,
        hp: 100,
        abilities: [
          Ability('Gel', Trigger.after, [
            Effect(Kind.freeze, target: Target.enemy, chance: .5, turns: 1),
          ]),
        ],
      ),
      Fighter(
        'healer',
        'Soin',
        'Test',
        100,
        hp: 100,
        abilities: [
          Ability('Soin', Trigger.turn, [
            Effect(Kind.heal, target: Target.injured, value: 5),
          ]),
        ],
      ),
    ];
    const raid = Raid(
      enemyAttack: 100,
      enemyHp: 100000,
      enemies: 1,
      turns: 100,
      waves: 1,
    );
    final estimate = optimizer.estimateAttacks(cards, raid)['ice']!.attacks;
    final simulated = const MonteCarloSimulationEngine().run(
      cards,
      raid,
      [],
      12000,
    );
    expect(estimate, closeTo(simulated.cards['ice']!.attacks, .15));
  });

  test('le bouclier de la Colline est comparé à équipement identique', () {
    const raid = Raid();
    final cards = initialCards.map((card) => card.withOwnership(true)).toList();
    final items = initialItems.map((item) => item.copy(owned: true)).toList();
    final byId = {for (final card in cards) card.id: card};
    final gear = {for (final item in items) item.id: item};
    final fixed = [
      gear['tengen-blades']!.applyTo(byId['toshiro']!),
      gear['hyorinmaru']!.applyTo(byId['yamamoto']!),
      gear['enma']!.applyTo(byId['ichigo']!),
      gear['hogyoku']!.applyTo(byId['yhwach']!),
      byId['kisuke']!,
    ];
    final attack = OwnedTeamOptimizer.referenceEnemyAttack(cards, raid);
    final bare = optimizer.estimateAttacks(fixed, raid, enemyAttack: attack);
    final hill = optimizer.estimateAttacks(
      fixed.map(initialLocations.single.applyTo).toList(),
      raid,
      enemyAttack: attack,
    );
    expect(
      hill['toshiro']!.attacks - bare['toshiro']!.attacks,
      inExclusiveRange(0, 1),
    );
    expect(
      hill['yhwach']!.attacks,
      greaterThanOrEqualTo(bare['yhwach']!.attacks),
    );
  });

  test(
    'le bouclier initial est identique en proportion et la résurrection donne une seconde vie',
    () {
      const raid = Raid();
      final byId = {for (final card in initialCards) card.id: card};
      final lineup = [
        for (final id in ['toshiro', 'yamamoto', 'yhwach', 'kisuke', 'ichigo'])
          byId[id]!,
      ];
      final attacks = optimizer.estimateAttacks(
        lineup,
        raid,
        enemyAttack: raid.enemyStats(initialCards).attack,
      );

      final yamamoto = attacks['yamamoto']!;
      final kisuke = attacks['kisuke']!;
      expect(
        yamamoto.openingShield / byId['yamamoto']!.maxHp,
        closeTo(.08, .000001),
      );
      expect(
        kisuke.openingShield / byId['kisuke']!.maxHp,
        closeTo(.08, .000001),
      );
      expect(yamamoto.attacks, 4);
      expect(kisuke.attacks, 4);
      expect(attacks['toshiro']!.attacks, closeTo(6.28, .01));
      expect(attacks['yhwach']!.attacks, closeTo(7.51, .01));

      final recommendation = optimizer.recommend(
        initialCards.map((card) => card.withOwnership(true)).toList(),
        raid,
        initialSynergies,
      )!;
      final strongerOpponent = optimizer.estimateAttacks(
        lineup,
        raid,
        enemyAttack: recommendation.enemyAttack,
      );
      expect(recommendation.enemyAttack, closeTo(1800.625, .000001));
      expect(strongerOpponent['yamamoto']!.attacks, 3);
      expect(strongerOpponent['kisuke']!.attacks, 3);
      // L’aura de Yamamoto augmente l’ATK avec laquelle Kisuke soigne.
      expect(strongerOpponent['toshiro']!.attacks, closeTo(5.14, .01));
      expect(strongerOpponent['yhwach']!.attacks, closeTo(5.50, .01));
      expect(
        strongerOpponent['yamamoto']!.openingShield,
        yamamoto.openingShield,
      );
      expect(strongerOpponent['kisuke']!.openingShield, kisuke.openingShield);

      double damage(List<Fighter> order) {
        final attacks = optimizer.estimateAttacks(
          order,
          raid,
          enemyAttack: recommendation.enemyAttack,
        );
        return const PlacementEngine()
            .estimateOrder(
              order,
              attacks: attacks.map(
                (id, estimate) => MapEntry(id, estimate.attacks),
              ),
              transformed: {'ichigo': OwnedTeamOptimizer.transformationShare},
              synergies: initialSynergies,
            )
            .total;
      }

      expect(
        damage([...lineup.take(3), lineup[4], lineup[3]]),
        greaterThan(damage(lineup)),
      );
    },
  );

  test('éliminer une cible gelée laisse son remplaçant riposter', () {
    const fighter = Fighter(
      'ice',
      'Glace',
      'Test',
      100,
      hp: 100,
      abilities: [
        Ability('Gel', Trigger.after, [
          Effect(Kind.freeze, target: Target.enemy, turns: 1),
        ]),
      ],
    );
    const raid = Raid(enemyAttack: 100, enemyHp: 30, enemies: 5, waves: 1);
    final forecast = optimizer.estimateAttacks([fighter], raid)['ice']!.attacks;
    final combat = const MonteCarloSimulationEngine().run(
      [fighter],
      raid,
      [],
      1,
    );
    expect(forecast, 4);
    expect(combat.cards['ice']!.attacks, forecast);
    expect(combat.cards['ice']!.blocked, 0);
  });

  test(
    'la recherche évalue tous les ordres même avec un seul soigneur de réserve',
    () {
      final cards = [
        const Fighter(
          'healer',
          'Soin',
          'Test',
          100,
          owned: true,
          abilities: [
            Ability('Soin', Trigger.turn, [
              Effect(Kind.heal, target: Target.injured, value: 10),
            ]),
          ],
        ),
        for (var i = 0; i < 4; i++)
          Fighter('ally-$i', 'Allié $i', 'Test', 100, owned: true),
      ];
      final current = cards.map((card) => card.id).toList();
      final result = optimizer.recommend(
        cards,
        const Raid(enemyAttack: 0),
        [],
        currentOrder: current,
      )!;
      expect(result.evaluated, 120);
      expect(result.placement.order.map((card) => card.id), current);
    },
  );

  test('le soin de réserve agit dès le premier tour après résurrection', () {
    const raid = Raid(enemyAttack: 100, enemyHp: 100000, enemies: 1, waves: 1);
    for (final dodge in [0.0, .25]) {
      final cards = [
        Fighter(
          'revive',
          'Retour',
          'Test',
          100,
          hp: 100,
          abilities: [
            const Ability('Résurrection', Trigger.death, [
              Effect(Kind.revive, value: .2),
            ], limit: 1),
            Ability('Esquive', Trigger.active, [
              Effect(Kind.dodge, chance: dodge),
            ]),
          ],
        ),
        const Fighter(
          'healer',
          'Soin',
          'Test',
          100,
          abilities: [
            Ability('Soin', Trigger.turn, [
              Effect(Kind.heal, target: Target.injured, value: 11),
            ]),
          ],
        ),
      ];
      final forecast = optimizer.estimateAttacks(cards, raid)['revive']!;
      final result = const MonteCarloSimulationEngine().run(
        cards,
        raid,
        [],
        dodge == 0 ? 1 : 5000,
      );
      if (dodge == 0) expect(forecast.attacks, 7);
      expect(forecast.attacks, closeTo(result.cards['revive']!.attacks, .12));
    }
  });

  test('une résurrection peut donner une attaque même avec peu de PV', () {
    const fighter = Fighter(
      'revive',
      'Retour',
      'Test',
      100,
      abilities: [
        Ability(
          'Retour',
          Trigger.death,
          [Effect(Kind.revive, value: .1)],
          chance: .5,
          limit: 2,
        ),
      ],
    );
    final playerFirst = optimizer.estimateAttacks([
      fighter,
    ], const Raid(enemyAttack: 500));
    final enemyFirst = optimizer.estimateAttacks([
      fighter,
    ], const Raid(enemyAttack: 500, enemyFirst: true));
    expect(playerFirst['revive']!.withoutAbilities, 1);
    expect(playerFirst['revive']!.attacks, 1.75);
    expect(enemyFirst['revive']!.withoutAbilities, 0);
    expect(enemyFirst['revive']!.attacks, .75);
  });

  test('le soin par tour des alliés prolonge la survie depuis la réserve', () {
    const team = [
      Fighter('front', 'Carte en jeu', 'Test', 300, hp: 100),
      Fighter(
        'healer',
        'Soigneur',
        'Test',
        100,
        hp: 100,
        abilities: [
          Ability('Soin', Trigger.turn, [
            Effect(
              Kind.heal,
              target: Target.injured,
              value: .10,
              basis: Basis.attack,
            ),
          ]),
        ],
      ),
    ];
    final attacks = optimizer.estimateAttacks(
      team,
      const Raid(enemyAttack: 100),
    );
    expect(attacks['front']!.attacks, 5);
    expect(attacks['healer']!.attacks, 5);
    final disabled = optimizer.estimateAttacks(
      team,
      const Raid(enemyAttack: 100, reserveSupport: false),
    );
    expect(disabled['front']!.attacks, disabled['front']!.withoutAbilities);
  });

  test(
    'la recherche approximative utilise aussi les cartes hors de l’équipe',
    () {
      final cards = [
        for (var index = 0; index < 9; index++)
          Fighter(
            '$index',
            'Carte $index',
            'Test',
            100 + index.toDouble(),
            owned: true,
          ),
      ];
      final result = optimizer.recommend(
        cards,
        const Raid(),
        [],
        currentOrder: const ['0', '1', '2', '3', '4'],
      )!;
      expect(result.exhaustive, isFalse);
      expect(result.placement.order.map((card) => card.id).toSet(), {
        '4',
        '5',
        '6',
        '7',
        '8',
      });
    },
  );

  test('la recherche approximative conserve l’ordre actuel à égalité', () {
    final cards = [
      for (var index = 0; index < 10; index++)
        Fighter('$index', 'Carte $index', 'Test', 100, owned: true),
    ];
    const currentOrder = ['9', '8', '7', '6', '5'];
    final result = optimizer.recommend(
      cards,
      const Raid(),
      [],
      currentOrder: currentOrder,
    )!;

    expect(result.exhaustive, isFalse);
    expect(result.evaluated, greaterThan(384));
    expect(result.placement.order.map((card) => card.id), currentOrder);
  });

  test('la recherche retrouve le meilleur ordre de placement de l’équipe', () {
    const raid = Raid();
    const team = [
      Fighter(
        'support',
        'Support',
        'Test',
        50,
        owned: true,
        abilities: [
          Ability('Résistance', Trigger.alive, [
            Effect(Kind.resist, value: .5, target: Target.allies),
          ], presence: Presence.team),
        ],
      ),
      Fighter('a', 'A', 'Test', 150, owned: true),
      Fighter('b', 'B', 'Test', 150, owned: true),
      Fighter('c', 'C', 'Test', 150, owned: true),
      Fighter('d', 'D', 'Test', 150, owned: true),
    ];
    final cards = [
      ...team,
      for (var index = 0; index < 5; index++)
        Fighter('extra-$index', 'Extra $index', 'Test', 1, owned: true),
    ];
    final enemyAttack = OwnedTeamOptimizer.referenceEnemyAttack(cards, raid);
    final placement = const PlacementEngine().bestOrder(
      team,
      attacksForOrder: (order) => optimizer
          .estimateAttacks(order, raid, enemyAttack: enemyAttack)
          .map((id, estimate) => MapEntry(id, estimate.attacks)),
      transformed: {},
      synergies: [],
    );
    final result = optimizer.recommend(
      cards,
      raid,
      [],
      currentOrder: team.map((card) => card.id).toList(),
    )!;

    expect(placement.best.order.last.id, 'support');
    expect(result.placement.order, placement.best.order);
    expect(result.placement.total, closeTo(placement.best.total, .000001));
    expect(result.enemyAttack, enemyAttack);
  });
}
