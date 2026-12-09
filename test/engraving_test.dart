import 'package:flutter_test/flutter_test.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:fandomaster_raid_simulator/domain/simulation.dart';

void main() {
  test('les grades appliquent les bonus et malus en pourcentage', () {
    for (final entry in engravingGrades.entries) {
      for (final type in [EngravingType.attack, EngravingType.hp, EngravingType.ability]) {
        final fighter = Fighter('a', 'A', 'Monde', 1000, hp: 2000,
            engravingType: type, engravingGrade: entry.key,
            abilities: const [Ability('Test', Trigger.turn, [Effect(Kind.attack, value: .5)])]);
        final restored = Fighter.fromJson(fighter.toJson()).withEngraving();
        final rate = entry.value / 100;
        expect(restored.attack, closeTo(1000 * (1 + (type == EngravingType.attack ? rate : type == EngravingType.hp ? -rate : -rate / 2)), 1e-8));
        expect(restored.maxHp, closeTo(2000 * (1 + (type == EngravingType.hp ? rate : type == EngravingType.attack ? -rate : -rate / 2)), 1e-8));
        expect(restored.abilities.single.effects.single.value, closeTo(.5 * (1 + (type == EngravingType.ability ? 2 * rate : 0)), 1e-8));
        expect(restored.withEngraving().attack, restored.attack);
        expect(fighter.withOwnership(true).engravingGrade, entry.key);
      }
    }
  });

  test('la gravure en pourcentage suit l’évolution', () {
    const fighter = Fighter('a', 'A', 'Monde', 1000, hp: 2000,
      evolution: EvolutionStage.ascension, engravingType: EngravingType.attack, engravingGrade: 'F');
    final effective = fighter.withEngraving();
    expect(effective.attack, closeTo(1313, 1e-8));
    expect(effective.maxHp, closeTo(2574, 1e-8));
  });

  test('la gravure persiste et ne modifie que les valeurs pertinentes', () {
    const fighter = Fighter(
      'a',
      'A',
      'Monde',
      100,
      hp: 200,
      engravingAbility: .1,
      engravingAttack: -20,
      engravingHp: -30,
      abilities: [
        Ability(
          'Soin',
          Trigger.turn,
          [
            Effect(
              Kind.heal,
              value: .05,
              basis: Basis.health,
              turns: 3,
              stacks: 2,
              chance: .3,
            ),
            Effect(Kind.heal, value: 10, basis: Basis.fixed),
          ],
          chance: .5,
          threshold: .35,
          limit: 2,
        ),
      ],
    );
    final restored = Fighter.fromJson(fighter.toJson());
    final effective = restored.withEngraving();
    expect(effective.attack, 80);
    expect(effective.maxHp, 170);
    final ability = effective.abilities.single;
    expect(ability.chance, closeTo(.55, 1e-9));
    expect(ability.threshold, .35);
    expect(ability.limit, 2);
    expect(ability.effects.first.value, closeTo(.055, 1e-9));
    expect(ability.effects.first.chance, closeTo(.33, 1e-9));
    expect(ability.effects.first.turns, 3);
    expect(ability.effects.first.stacks, 2);
    expect(ability.effects.last.value, 10);
    expect(effective.withEngraving().attack, 80);
    expect(fighter.attack, 100);
  });

  test('les deux moteurs utilisent les statistiques gravées', () {
    const base = Fighter('a', 'A', 'Monde', 100, hp: 100);
    const engraved = Fighter(
      'a',
      'A',
      'Monde',
      100,
      hp: 100,
      engravingAttack: 100,
    );
    const raid = Raid(
      enemies: 1,
      enemyHp: 100000,
      enemyAttack: 0,
      waves: 1,
      turns: 1,
    );
    const monte = MonteCarloSimulationEngine();
    expect(
      monte.run([engraved], raid, [], 1).total.damage,
      greaterThan(monte.run([base], raid, [], 1).total.damage),
    );
    const average = AverageSimulationEngine();
    expect(
      average.run([engraved], raid, const Averages(), []).total.damage,
      greaterThan(average.run([base], raid, const Averages(), []).total.damage),
    );
  });
}
