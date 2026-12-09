import 'dart:io';

import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('raid-test-');
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test(
    'la fusion conserve les données locales et remplace les identifiants importés',
    () async {
      const fighters = [
        Fighter('a', 'Ancien', 'Monde local', 1, owned: true),
        Fighter('b', 'B', 'Monde local', 1),
        Fighter('c', 'C', 'Monde local', 1),
        Fighter('d', 'D', 'Monde local', 1),
        Fighter('e', 'E', 'Monde local', 1),
      ];
      const local = Library(
        cards: fighters,
        worlds: ['Univers local'],
        teams: [
          Team(
            'local-team',
            'Équipe locale',
            ['a', 'b', 'c', 'd', 'e'],
            itemIds: {'a': 'local-item'},
          ),
        ],
        items: [
          LoadoutBonus('local-item', 'Objet local', []),
          LoadoutBonus('shared-item', 'Ancien objet', []),
        ],
        locations: [LoadoutBonus('local-place', 'Lieu local', [])],
        synergies: [Synergy.allWorlds(2, .01)],
        raid: Raid(waves: 3),
        profiles: {'local': Raid(waves: 4), 'partagé': Raid(waves: 5)},
      );
      const incoming = Library(
        cards: [
          Fighter('a', 'Importé', 'Monde importé', 200, art: 'portrait'),
          ...fighters,
        ],
        worlds: ['Univers importé'],
        teams: [
          Team('imported-team', 'Équipe importée', ['a', 'b', 'c', 'd', 'e']),
        ],
        items: [
          LoadoutBonus('shared-item', 'Objet importé', [], quantity: 2),
          LoadoutBonus('new-item', 'Nouvel objet', []),
        ],
        locations: [LoadoutBonus('new-place', 'Nouveau lieu', [])],
        synergies: [Synergy.allWorlds(2, .05), Synergy.allWorlds(3, .1)],
        raid: Raid(waves: 9),
        profiles: {'partagé': Raid(waves: 7), 'importé': Raid(waves: 8)},
      );
      // Keep imported identities unique, as required of a valid backup.
      final imported = incoming.copy(
        cards: [incoming.cards.first, ...incoming.cards.skip(2)],
      );
      final merged = local.mergeImport(imported);
      expect(merged.cards.map((card) => card.id), ['a', 'b', 'c', 'd', 'e']);
      expect(merged.cards.first.name, 'Importé');
      expect(merged.cards.first.art, 'portrait');
      expect(merged.cards.first.owned, isFalse);
      expect(merged.items.map((item) => item.id), [
        'local-item',
        'shared-item',
        'new-item',
      ]);
      expect(merged.item('shared-item')!.quantity, 2);
      expect(merged.locations.map((place) => place.id), [
        'local-place',
        'new-place',
      ]);
      expect(merged.teams.map((team) => team.id), [
        'local-team',
        'imported-team',
      ]);
      expect(merged.worlds, containsAll(['Univers local', 'Univers importé']));
      expect(merged.synergies.first.attack, .05);
      expect(merged.raid.waves, 3);
      expect(merged.profiles['partagé']!.waves, 7);
      expect(
        merged.profiles.keys,
        containsAll(['local', 'partagé', 'importé']),
      );
      expect(Library.parse(merged.export()).toJson(), merged.toJson());

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = await LibraryStore.open(
        prefs,
        snapshotDirectory: directory,
      );
      addTearDown(store.dispose);
      await store.save(merged);
      final reopened = await LibraryStore.open(
        prefs,
        snapshotDirectory: directory,
      );
      addTearDown(reopened.dispose);
      expect(reopened.state.toJson(), merged.toJson());
    },
  );

  test(
    'le premier lancement charge les fiches et les portraits de départ',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final store = await LibraryStore.open(
        preferences,
        snapshotDirectory: directory,
      );
      addTearDown(store.dispose);

      final cards = store.state.cards;
      expect(cards, hasLength(10));
      expect(cards.every((card) => !card.owned && card.art.isNotEmpty), isTrue);
      expect(cards.firstWhere((card) => card.id == 'yhwach').hp, 1401);
      expect(
        cards.map((card) => card.name),
        containsAll(['Qifrey', 'Asakura Hao', 'Seth']),
      );
      expect(preferences.getKeys(), isEmpty);
    },
  );

  test('le chargement conserve la collection enregistrée', () async {
    const saved = Library(
      cards: [
        Fighter(
          'yhwach',
          'Yhwach personnalisé',
          'Bleach',
          1300,
          hp: 1200,
          owned: true,
        ),
      ],
      teams: [],
    );
    final snapshot = saved.export();
    SharedPreferences.setMockInitialValues({'raid-laboratory-v1': snapshot});
    final preferences = await SharedPreferences.getInstance();
    final store = await LibraryStore.open(
      preferences,
      snapshotDirectory: directory,
    );
    addTearDown(store.dispose);

    expect(store.state.toJson(), saved.toJson());
    expect(preferences.getString('raid-laboratory-v1'), snapshot);
  });

  test('cocher une carte de départ ne sauvegarde pas ses portraits', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = await LibraryStore.open(
      preferences,
      snapshotDirectory: directory,
    );
    addTearDown(store.dispose);

    await Future.wait([
      store.setOwned('toshiro', true),
      store.setOwned('yhwach', true),
      store.setOwned('toshiro', false),
      store.setItemOwned('enma', true),
    ]);
    expect(preferences.getKeys(), {'raid-laboratory-owned-cards'});
    expect(
      preferences.getString('raid-laboratory-owned-cards')!.length,
      lessThan(100),
    );

    await preferences.reload();
    final reopened = await LibraryStore.open(
      preferences,
      snapshotDirectory: directory,
    );
    addTearDown(reopened.dispose);
    expect(
      reopened.state.cards.where((card) => card.owned).map((card) => card.id),
      ['yhwach'],
    );
    expect(reopened.state.cards.first.art, store.state.cards.first.art);
    expect(reopened.state.item('enma')!.owned, isTrue);
    expect(Library.parse(reopened.state.export()).cards[1].owned, isTrue);
  });

  test(
    'les quantités sont conservées et les anciennes possessions migrent',
    () async {
      SharedPreferences.setMockInitialValues({
        'raid-laboratory-owned-cards':
            '{"revision":"","ids":[],"itemIds":["enma"]}',
      });
      final preferences = await SharedPreferences.getInstance();
      final store = await LibraryStore.open(
        preferences,
        snapshotDirectory: directory,
      );
      addTearDown(store.dispose);
      expect(store.state.item('enma')!.quantity, 1);
      await store.setItemQuantity('enma', 3);
      final reopened = await LibraryStore.open(
        preferences,
        snapshotDirectory: directory,
      );
      addTearDown(reopened.dispose);
      expect(reopened.state.item('enma')!.quantity, 3);
      expect(Library.parse(reopened.state.export()).item('enma')!.quantity, 3);
    },
  );

  test(
    'une sauvegarde complète remplace la liste locale de cartes possédées',
    () async {
      const saved = Library(
        cards: [Fighter('custom', 'Carte', 'Test', 100, art: 'portrait')],
        teams: [],
      );
      final snapshot = saved.export();
      SharedPreferences.setMockInitialValues({'raid-laboratory-v1': snapshot});
      final preferences = await SharedPreferences.getInstance();
      final store = LibraryStore(preferences);
      addTearDown(store.dispose);

      await store.setOwned('custom', true);
      expect(preferences.getString('raid-laboratory-v1'), snapshot);
      expect(LibraryStore(preferences).state.cards.single.owned, isTrue);

      await store.save(saved);
      await preferences.reload();
      final reopened = LibraryStore(preferences);
      addTearDown(reopened.dispose);
      expect(reopened.state.toJson(), saved.toJson());
    },
  );

  test('une grande sauvegarde est conservée dans un fichier', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = await LibraryStore.open(
      preferences,
      snapshotDirectory: directory,
    );
    addTearDown(store.dispose);
    final saved = Library(
      cards: [
        Fighter(
          'custom',
          'Carte',
          'Test',
          100,
          art: 'a' * 10000000,
          owned: true,
        ),
      ],
      teams: [],
    );
    await store.save(saved);
    expect(preferences.getString('raid-laboratory-v1'), isNull);
    final reopened = await LibraryStore.open(
      preferences,
      snapshotDirectory: directory,
    );
    addTearDown(reopened.dispose);
    expect(reopened.state.toJson(), saved.toJson());
    await reopened.setOwned('custom', false);
    final reloaded = await LibraryStore.open(
      preferences,
      snapshotDirectory: directory,
    );
    addTearDown(reloaded.dispose);
    expect(reloaded.state.cards.single.owned, isFalse);
    expect(reloaded.state.cards.single.art.length, 10000000);
  });

  test(
    'une ancienne sauvegarde reste accessible après une nouvelle écriture',
    () async {
      const old = Library(
        cards: [Fighter('old', 'Ancienne', 'Test', 1)],
        teams: [],
      );
      SharedPreferences.setMockInitialValues({
        'raid-laboratory-v1': old.export(),
      });
      final preferences = await SharedPreferences.getInstance();
      final store = await LibraryStore.open(
        preferences,
        snapshotDirectory: directory,
      );
      addTearDown(store.dispose);
      expect(store.state.cards.single.id, 'old');
      const updated = Library(
        cards: [Fighter('new', 'Nouvelle', 'Test', 2)],
        teams: [],
      );
      await store.save(updated);
      final reopened = await LibraryStore.open(
        preferences,
        snapshotDirectory: directory,
      );
      addTearDown(reopened.dispose);
      expect(reopened.state.cards.single.id, 'new');
    },
  );
}
