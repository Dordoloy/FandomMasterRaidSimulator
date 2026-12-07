import 'package:fandomaster_raid_simulator/domain/ability_catalog.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:fandomaster_raid_simulator/domain/placement.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coups multiples accepte de 2 à 5 coups et de 0 à 100 % d’ATK', () {
    const type = AbilityType.multiHit;
    for (final (stacks, power) in [(2.0, 0.0), (3.0, 42.5), (5.0, 100.0)]) {
      final values = {'stacks': stacks, 'power': power};
      final ability = Ability.fromJson(type.create(values).toJson());
      expect(ability.catalogValues, values);
      expect(ability.trigger, Trigger.before);
      expect(ability.chance, 1);
      expect(ability.effects.single.kind, Kind.multiHit);
      expect(ability.effects.single.stacks, stacks.toInt());
      expect(ability.effects.single.value, power / 100);
    }
    for (final (stacks, power) in [
      (1.0, 50.0),
      (6.0, 50.0),
      (2.5, 50.0),
      (2.0, -.1),
      (2.0, 100.1),
    ]) {
      expect(
        () => type.create({'stacks': stacks, 'power': power}),
        throwsArgumentError,
      );
    }
  });

  test(
    'le bouclier initial choisit sa cible et conserve la valeur historique',
    () {
      final legacy = AbilityType.openingShield.create({'power': 20});
      final team = AbilityType.openingShield.create({'power': 20, 'target': 1});
      expect(legacy.effects.single.target, Target.self);
      expect(team.effects.single.target, Target.allies);
      expect(Ability.fromJson(team.toJson()).catalogValues['target'], 1);
      expect(
        () => AbilityType.openingShield.create({'power': 20, 'target': 2}),
        throwsArgumentError,
      );
    },
  );
  test('rage vérifie les limites de puissance et de cumul', () {
    final ability = AbilityType.rage.create({'power': 15, 'stacks': 5});
    expect(ability.effects.single.kind, Kind.rage);
    expect(ability.effects.single.value, .15);
    expect(ability.effects.single.stacks, 5);
    expect(
      () => AbilityType.rage.create({'power': 15.1, 'stacks': 1}),
      throwsArgumentError,
    );
    expect(
      () => AbilityType.rage.create({'power': 1, 'stacks': 6}),
      throwsArgumentError,
    );
    expect(
      () => AbilityType.rage.create({'power': 1, 'stacks': 1.5}),
      throwsArgumentError,
    );
  });
  test('percée accepte une puissance de 0 à 80 %', () {
    final ability = AbilityType.pierce.create({'power': 80});
    expect(ability.effects.single.kind, Kind.pierce);
    expect(ability.effects.single.value, .8);
    expect(
      () => AbilityType.pierce.create({'power': 80.1}),
      throwsArgumentError,
    );
  });
  test('le vol de vie propose 17,5 % et accepte au plus 35 %', () {
    const type = AbilityType.lifeSteal;
    expect(type.preset!.fields.single.initial, 17.5);
    final ability = Ability.fromJson(type.create({'power': 17.5}).toJson());
    expect(ability.trigger, Trigger.active);
    expect(ability.effects.single.kind, Kind.lifeSteal);
    expect(ability.effects.single.value, .175);
    expect(
      ability.effects.single.description,
      contains('17,5 % des dégâts infligés'),
    );
    expect(() => type.create({'power': 35.1}), throwsArgumentError);
  });

  test('le catalogue conserve tous les types des captures', () {
    expect(AbilityType.values, hasLength(59));
    expect(AbilityType.values.map((type) => type.label).toSet(), hasLength(59));
    final pending = AbilityType.familyDamage.create({});
    expect(pending.name, 'Dégâts contre une famille');
    expect(pending.effects, isEmpty);
    expect(Ability.fromJson(pending.toJson()).catalogId, 'familyDamage');
  });

  test('la résistance au gel et à l’étourdissement est plafonnée à 35 %', () {
    const type = AbilityType.controlResist;
    expect(type.preset!.fields, hasLength(1));
    for (final power in [0.0, 17.5, 35.0]) {
      final ability = Ability.fromJson(type.create({'power': power}).toJson());
      expect(ability.trigger, Trigger.active);
      expect(ability.effects.single.kind, Kind.controlResist);
      expect(ability.effects.single.target, Target.self);
      expect(ability.effects.single.value, power / 100);
    }
    expect(() => type.create({'power': -.1}), throwsArgumentError);
    expect(() => type.create({'power': 35.1}), throwsArgumentError);
  });

  test('le critique respecte les bornes visibles et alimente les dégâts', () {
    expect(
      () => AbilityType.critical.create({'chance': 35.1, 'multiplier': 2}),
      throwsArgumentError,
    );
    expect(
      () => AbilityType.critical.create({'chance': 35, 'multiplier': 3.1}),
      throwsArgumentError,
    );
    final critical = AbilityType.critical.create({
      'chance': 17.5,
      'multiplier': 2,
    });
    final reloaded = Ability.fromJson(critical.toJson());
    expect(reloaded.catalogValues, {'chance': 17.5, 'multiplier': 2});
    expect(reloaded.chance, .175);

    final fighter = Fighter('test', 'Test', 'Test', 100, abilities: [reloaded]);
    final score = const PlacementEngine().estimateOrder(
      [fighter],
      attacks: {fighter.id: 1},
      transformed: {},
      synergies: [],
    );
    expect(score.total, closeTo(35.25, .0001));
  });

  test('la réduction d’ATK de la brûlure est facultative et sauvegardée', () {
    const values = {'power': 8.0, 'chance': 50.0, 'turns': 2.0};
    expect(AbilityType.burn.create(values).effects.single.attackReduction, 0);
    final burn = AbilityType.burn.create({...values, 'attackReduction': 25.5});
    final reloaded = Ability.fromJson(burn.toJson());
    expect(reloaded.catalogValues['attackReduction'], 25.5);
    expect(reloaded.effects.single.attackReduction, .255);
    expect(reloaded.effects.single.description, contains('ATK −25,5 %'));
    expect(
      () => AbilityType.burn.create({...values, 'attackReduction': 101}),
      throwsArgumentError,
    );
  });

  test(
    'les valeurs de transformation alimentent le seuil, le soin, l’ATK et la résistance',
    () {
      final values = <String, double>{
        'threshold': 45,
        'heal': 20,
        'attack': 30,
        'resist': 15,
      };
      final ability = AbilityType.transformation.create(values);
      expect(ability.trigger, Trigger.threshold);
      expect(ability.threshold, .45);
      expect(ability.limit, 1);
      expect(ability.effects.map((effect) => effect.kind), [
        Kind.transform,
        Kind.heal,
        Kind.attack,
        Kind.resist,
      ]);
      expect(ability.effects.map((effect) => effect.value), [0, .20, .30, .15]);
      expect(ability.effects[1].basis, Basis.health);
      expect(
        () => AbilityType.transformation.create({...values, 'threshold': 91}),
        throwsArgumentError,
      );
      expect(
        () => AbilityType.transformation.create({...values, 'heal': 41}),
        throwsArgumentError,
      );
      expect(
        () => AbilityType.transformation.create({...values, 'attack': 61}),
        throwsArgumentError,
      );
      expect(
        () => AbilityType.transformation.create({...values, 'resist': 31}),
        throwsArgumentError,
      );
    },
  );
}
