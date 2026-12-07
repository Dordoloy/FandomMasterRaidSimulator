import 'dart:convert';

import 'package:fandomaster_raid_simulator/data/ability_catalog_store.dart';
import 'package:fandomaster_raid_simulator/data/ability_sheet.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _headers =
    'Capacité,Nom,Déclencheur,Présence,Probabilité,Seuil PV,Limite,Transformé,'
    'Allié même univers,,Capacité du champ,Clé,Libellé,Minimum,Maximum,'
    'Valeur initiale,Valeur par défaut,Entier,,Capacité de l’effet,Effet,Cible,'
    'Base,Valeur,Chance de l’effet,Tours,Cumuls,Règle de cumul,Persistant,'
    'Multiplicatif,Purifie,Réduction ATK';

String _catalog({String reference = r'$power%'}) {
  final row = [
    'doubleShield',
    '"Bouclier, dit ""double"""',
    'combat',
    'team',
    '75%',
    '',
    '1',
    '',
    'OUI',
    '',
    'doubleShield',
    'power',
    'Puissance (%)',
    '0',
    '100',
    '"17,5"',
    '20',
    '',
    '',
    'doubleShield',
    'shield',
    'allies',
    'health',
    reference,
  ].join(',');
  final secondEffect =
      '${List.filled(19, '').join(',')},doubleShield,'
      'heal,allies,health,$reference';
  return '\uFEFF$_headers\r\n$row\r\n$secondEffect';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'la colonne facultative de vol de vie remplace le soin de compatibilité',
    () {
      final cells = [
        'lifeSteal',
        'Vol de vie',
        'active',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        'lifeSteal',
        'power',
        'PV volés',
        '0',
        '35',
        '"17,5"',
        '',
        '',
        '',
        'lifeSteal',
        'heal',
        'self',
        'fixed',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        r'$power%',
      ];
      final entry = parseAbilitySheet(
        '$_headers,Vol de vie (%)\n${cells.join(',')}',
      ).single;
      expect(entry.preset!.fields.single.max, 35);
      expect(entry.preset!.fields.single.initial, 17.5);
      final ability = entry.create({'power': 17.5});
      expect(ability.effects.single.kind, Kind.lifeSteal);
      expect(ability.effects.single.value, .175);
    },
  );

  test('Un nouveau modèle compose des effets à partir de ses champs', () {
    final entry = parseAbilitySheet(_catalog()).single;
    expect(entry.label, 'Bouclier, dit "double"');
    expect(entry.preset!.fields.single.initial, 17.5);
    final ability = entry.create({});
    expect(ability.catalogId, 'doubleShield');
    expect(ability.catalogValues, {'power': 20});
    expect(ability.trigger, Trigger.combat);
    expect(ability.presence, Presence.team);
    expect(ability.chance, .75);
    expect(ability.limit, 1);
    expect(ability.requiresWorldAlly, isTrue);
    expect(ability.effects.map((effect) => effect.kind), [
      Kind.shield,
      Kind.heal,
    ]);
    expect(ability.effects.map((effect) => effect.value), [.2, .2]);
    expect(entry.create({'power': 42.5}).effects.first.value, .425);
  });

  test('Une référence à un champ absent indique sa ligne et sa colonne', () {
    expect(
      () => parseAbilitySheet(_catalog(reference: r'$missing%')),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Ligne 2, Valeur'),
        ),
      ),
    );
  });

  test(
    'le catalogue par défaut complète les coups multiples en cache',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var csv = _catalog();
      final store = AbilityCatalogStore(
        prefs,
        client: () =>
            MockClient((_) async => http.Response.bytes(utf8.encode(csv), 200)),
      );
      addTearDown(store.dispose);

      for (final suffix in ['', '\nmultiHit,Coups multiples']) {
        csv = '${_catalog()}$suffix';
        await store.refresh();
        expect(store.state.error, isNull);
        final model = store.state.snapshot.abilities.singleWhere(
          (entry) => entry.id == 'multiHit',
        );
        expect(
          model.create({'stacks': 3, 'power': 50}).effects.single.stacks,
          3,
        );
      }

      final reopened = AbilityCatalogStore(prefs);
      addTearDown(reopened.dispose);
      final model = reopened.state.snapshot.abilities.singleWhere(
        (entry) => entry.id == 'multiHit',
      );
      expect(model.hasEffects, isTrue);
    },
  );

  test(
    'Une synchronisation invalide conserve le dernier catalogue valide',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var csv = _catalog();
      Uri? requested;
      final store = AbilityCatalogStore(
        prefs,
        client: () => MockClient((request) async {
          requested = request.url;
          return http.Response.bytes(utf8.encode(csv), 200);
        }),
      );
      addTearDown(store.dispose);
      expect(store.state.snapshot.abilities, hasLength(59));

      await store.refresh(
        source:
            'https://docs.google.com/spreadsheets/d/e/sheet/pub?gid=24&output=csv',
      );
      expect(requested!.queryParameters, {
        'gid': '24',
        'single': 'true',
        'output': 'csv',
      });
      expect(store.state.error, isNull);
      final good = store.state.snapshot;
      expect(good.abilities.single.id, 'doubleShield');

      csv = _catalog(reference: r'$missing');
      await store.refresh();
      expect(store.state.error, contains('champ inconnu'));
      expect(store.state.snapshot, good);

      final reopened = AbilityCatalogStore(prefs);
      addTearDown(reopened.dispose);
      expect(reopened.state.snapshot.abilities.single.id, 'doubleShield');
      expect(reopened.state.snapshot.source, good.source);
      expect(reopened.state.snapshot.updatedAt, good.updatedAt);
    },
  );
}
