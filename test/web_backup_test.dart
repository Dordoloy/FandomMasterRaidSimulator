@TestOn('browser')
library;

import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('une sauvegarde de 10 Mo reste disponible après rechargement', () async {
    SharedPreferences.setMockInitialValues({
      'raid-laboratory-v1': const Library(cards: [], teams: []).export(),
    });
    final preferences = await SharedPreferences.getInstance();
    final store = await LibraryStore.open(preferences);
    addTearDown(store.dispose);
    final saved = Library(
      cards: [
        Fighter(
          'web-test',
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
    expect(
      Library.parse(preferences.getString('raid-laboratory-v1')!).cards,
      isEmpty,
    );
    final reopened = await LibraryStore.open(preferences);
    addTearDown(reopened.dispose);
    expect(reopened.state.toJson(), saved.toJson());
    await reopened.setOwned('web-test', false);
    final reloaded = await LibraryStore.open(preferences);
    addTearDown(reloaded.dispose);
    expect(reloaded.state.cards.single.owned, false);
    expect(reloaded.state.cards.single.art.length, 10000000);
  });
}
