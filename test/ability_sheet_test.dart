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
    'un ancien catalogue en cache masque la chance et corrige le soin d’équipe',
    () async {
      final first = List<String>.filled(32, '');
      first[0] = 'healTeam';
      first[1] = 'Soin équipe';
      first[2] = 'turn';
      first[3] = 'team';
      first[4] = r'$chance%';
      first[10] = 'healTeam';
      first[11] = 'power';
      first[12] = 'Soin ATK';
      first[13] = '0';
      first[14] = '100';
      first[19] = 'healTeam';
      first[20] = 'heal';
      first[21] = 'allies';
      first[22] = 'attack';
      first[23] = r'$power%';
      final second = List<String>.filled(32, '');
      second[10] = 'healTeam';
      second[11] = 'chance';
      second[12] = 'Chance';
      second[13] = '0';
      second[14] = '100';
      final csv = '$_headers\n${first.join(',')}\n${second.join(',')}';
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = AbilityCatalogStore(
        prefs,
        client: () =>
            MockClient((_) async => http.Response.bytes(utf8.encode(csv), 200)),
      );
      addTearDown(store.dispose);
      await store.refresh();
      expect(store.state.error, isNull);
      final model = store.state.snapshot.abilities.singleWhere(
        (a) => a.id == 'healTeam',
      );
      expect(model.preset!.fields.map((f) => f.key), ['power']);
      final ability = model.create({'power': 3});
      expect(ability.chance, 1);
      expect(ability.effects.single.basis, Basis.health);
      final reopened = AbilityCatalogStore(prefs);
      addTearDown(reopened.dispose);
      expect(
        reopened.state.snapshot.abilities
            .singleWhere((a) => a.id == 'healTeam')
            .preset!
            .fields
            .map((f) => f.key),
        ['power'],
      );
    },
  );

  test('le boost importé conserve le tour de déclenchement et la durée', () {
    final first = List<String>.filled(33, '');
    first[0] = 'attackOnce';
    first[1] = 'Boost';
    first[2] = 'turn';
    first[6] = '1';
    first[10] = 'attackOnce';
    first[11] = 'power';
    first[12] = 'Puissance';
    first[13] = '0';
    first[14] = '35';
    first[19] = 'attackOnce';
    first[20] = 'heal';
    first[21] = 'self';
    first[22] = 'fixed';
    first[25] = r'$duration';
    first[26] = r'$frontTurn';
    first[32] = r'$power%';
    final second = List<String>.filled(33, '');
    second[10] = 'attackOnce';
    second[11] = 'frontTurn';
    second[12] = 'Tour';
    second[13] = '1';
    second[14] = '5';
    second[17] = 'true';
    final third = List<String>.filled(33, '');
    third[10] = 'attackOnce';
    third[11] = 'duration';
    third[12] = 'Durée';
    third[13] = '0';
    third[14] = '1';
    third[17] = 'true';
    final entry = parseAbilitySheet(
      '$_headers,Boost d’attaque une fois (%)\n${first.join(',')}\n${second.join(',')}\n${third.join(',')}',
    ).single;
    final ability = entry.create({'power': 20, 'frontTurn': 3, 'duration': 0});
    expect(ability.effects.single.kind, Kind.attackOnce);
    expect(ability.effects.single.value, .2);
    expect(ability.effects.single.stacks, 3);
    expect(ability.effects.single.turns, 0);
  });

  test('la colonne de renvoi remplace le soin de compatibilité', () {
    final cells = List<String>.filled(33, '');
    cells[0] = 'reflect';
    cells[1] = 'Renvoi';
    cells[2] = 'active';
    cells[10] = 'reflect';
    cells[11] = 'power';
    cells[12] = 'Dégâts renvoyés';
    cells[13] = '0';
    cells[14] = '100';
    cells[19] = 'reflect';
    cells[20] = 'heal';
    cells[21] = 'self';
    cells[22] = 'fixed';
    cells[32] = r'$power%';
    final ability = parseAbilitySheet(
      '$_headers,Renvoi de dégâts (%)\n${cells.join(',')}',
    ).single.create({'power': 8});
    expect(ability.effects.single.kind, Kind.reflect);
    expect(ability.effects.single.value, .08);
  });

  test(
    'les extensions silence et première frappe remplacent le soin historique',
    () {
      for (final (id, marker, value, kind) in [
        ('silence', 'oui', '', Kind.silence),
        ('strongHit', '', r'$power%', Kind.strongHit),
      ]) {
        final cells = List<String>.filled(34, '');
        cells[0] = id;
        cells[1] = id;
        cells[2] = 'before';
        cells[10] = id;
        cells[11] = 'power';
        cells[12] = 'Puissance';
        cells[13] = '0';
        cells[14] = '1000';
        cells[19] = id;
        cells[20] = 'heal';
        cells[21] = 'self';
        cells[22] = 'fixed';
        cells[32] = marker;
        cells[33] = value;
        final entry = parseAbilitySheet(
          '$_headers,Silence,Première frappe (%)\n${cells.join(',')}',
        ).single;
        final effect = entry.create({'power': 120}).effects.single;
        expect(effect.kind, kind);
        if (kind == Kind.strongHit) expect(effect.value, 1.2);
      }
    },
  );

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
      expect(store.state.snapshot.abilities, hasLength(60));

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
