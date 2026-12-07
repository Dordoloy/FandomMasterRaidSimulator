import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'le premier lancement charge les fiches et les portraits de départ',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final store = await LibraryStore.open(preferences);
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
    final store = await LibraryStore.open(preferences);
    addTearDown(store.dispose);

    expect(store.state.toJson(), saved.toJson());
    expect(preferences.getString('raid-laboratory-v1'), snapshot);
  });

  test('cocher une carte de départ ne sauvegarde pas ses portraits', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = await LibraryStore.open(preferences);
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
    final reopened = await LibraryStore.open(preferences);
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
      final store = await LibraryStore.open(preferences);
      addTearDown(store.dispose);
      expect(store.state.item('enma')!.quantity, 1);
      await store.setItemQuantity('enma', 3);
      final reopened = await LibraryStore.open(preferences);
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
}
