import 'package:flutter_test/flutter_test.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';

void main() {
  test('les stades augmentent les statistiques de base une seule fois', () {
    for (final stage in EvolutionStage.values) {
      final fighter = Fighter('1', 'Test', 'Monde', 100,
          hp: 200, defense: 50, evolution: stage, engravingAttack: 10);
      final prepared = fighter.withEngraving().withEngraving();
      expect(prepared.attack, closeTo(100 * (1 + stage.bonus) + 10, 0.0001));
      expect(prepared.maxHp, closeTo(200 * (1 + stage.bonus), 0.0001));
      expect(prepared.defense, closeTo(50 * (1 + stage.bonus), 0.0001));
    }
  });

  test('le stade est conservé et les anciennes données restent compatibles', () {
    final fighter = Fighter('1', 'Test', 'Monde', 100,
        evolution: EvolutionStage.ascension);
    expect(Fighter.fromJson(fighter.toJson()).evolution, EvolutionStage.ascension);
    expect(Fighter.fromJson({...fighter.toJson()}..remove('evolution')).evolution,
        EvolutionStage.none);
    expect(fighter.withOwnership(true).evolution, EvolutionStage.ascension);
    expect(fighter.withEngraving().maxHp, closeTo(130, 0.0001));
  });
}
