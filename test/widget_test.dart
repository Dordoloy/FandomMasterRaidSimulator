import 'package:fandomaster_raid_simulator/data/library.dart';
import 'package:fandomaster_raid_simulator/main.dart';
import 'package:fandomaster_raid_simulator/domain/models.dart';
import 'package:fandomaster_raid_simulator/domain/recommendation.dart';
import 'package:fandomaster_raid_simulator/ui/common.dart';
import 'package:fandomaster_raid_simulator/ui/opponent_attack.dart';
import 'package:fandomaster_raid_simulator/ui/teams.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Un lieu enregistre des bonus positifs associés à un univers', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = LibraryStore(prefs);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Collection').first);
    await tapVisible(tester, find.widgetWithText(Tab, 'Lieux'));
    await tapVisible(tester, find.text('Créer un lieu'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nom'),
      'Mon lieu',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Univers des bonus du lieu'),
      'Bleach',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Bonus d’ATK (%)'),
      '-1',
    );
    await tapVisible(tester, find.text('Enregistrer le lieu'));
    expect(find.textContaining('Valeur ≥ 0'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Bonus d’ATK (%)'),
      '10',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Bonus de PV max (%)'),
      '20',
    );
    await tapVisible(tester, find.text('Enregistrer le lieu'));
    final venue = LibraryStore(
      prefs,
    ).state.locations.singleWhere((entry) => entry.name == 'Mon lieu');
    expect(venue.locationBonusWorld, 'Bleach');
    expect(venue.locationBonusAttack, .1);
    expect(venue.locationBonusHp, .2);
    router.go('/');
    await tester.pumpAndSettle();
  });
  testWidgets('Un objet conserve ses malus et les applique à son porteur', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = LibraryStore(preferences);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Collection').first);
    await tapVisible(tester, find.widgetWithText(Tab, 'Objets'));
    await tapVisible(tester, find.text('Créer un objet'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nom'),
      'Objet de test',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Univers de l’objet'),
      'Bleach',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Modification d’ATK (%)'),
      '-12,5',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Modification des PV max (%)'),
      '-6',
    );
    await tapVisible(tester, find.text('Enregistrer l’objet'));
    final item = store.state.items.singleWhere(
      (entry) => entry.name == 'Objet de test',
    );
    expect(item.attackModifier, -.125);
    expect(item.hpModifier, -.06);
    expect(item.world, 'Bleach');
    expect(item.worldAttack, .04);
    const fighter = Fighter('test', 'Test', 'Test', 100, hp: 200);
    expect(item.applyTo(fighter).attack, 87.5);
    expect(item.applyTo(fighter).maxHp, 188);
    final saved = LibraryStore(
      preferences,
    ).state.items.singleWhere((entry) => entry.id == item.id);
    expect(saved.attackModifier, -.125);
    expect(saved.hpModifier, -.06);
    expect(saved.world, 'Bleach');
    expect(saved.worldAttack, .04);
    await tapVisible(tester, find.text('Objet de test'));
    expect(
      tester
          .widget<TextFormField>(
            find.widgetWithText(TextFormField, 'Modification d’ATK (%)'),
          )
          .initialValue,
      '-12,5',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Modification des PV max (%)'),
      '-101',
    );
    await tapVisible(tester, find.text('Enregistrer l’objet'));
    expect(find.textContaining('Valeur ≥ -100'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Modification d’ATK (%)'),
      '20',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Modification des PV max (%)'),
      '0',
    );
    await tapVisible(tester, find.text('Enregistrer l’objet'));
    final updated = store.state.items.singleWhere(
      (entry) => entry.id == item.id,
    );
    expect(updated.attackModifier, .2);
    expect(updated.hpModifier, 0);
    router.go('/');
    await tester.pumpAndSettle();
  });
  testWidgets(
    'Les curseurs calculent les cinq placements et gardent leur valeur pendant la navigation',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            libraryProvider.overrideWith((ref) => LibraryStore(preferences)),
          ],
          child: const RaidApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Simulateur de placement'), findsOneWidget);
      expect(find.text('5e position'), findsOneWidget);
      expect(
        find.textContaining('Une attaque de base inflige 30 %'),
        findsOneWidget,
      );
      expect(find.text('Zone'), findsOneWidget);
      expect(find.text('Ordre recommandé'), findsOneWidget);
      expect(find.textContaining('120 ordres comparés'), findsOneWidget);
      expect(find.textContaining('5 ennemis au départ'), findsOneWidget);

      final recommendedScore = find.byKey(const ValueKey('recommended-score'));
      final previousScore = tester.widget<Text>(recommendedScore).data;
      final slider = tester
          .widgetList<Slider>(find.byType(Slider))
          .lastWhere((slider) => slider.divisions == 120);
      slider.onChanged!(7);
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
      expect(tester.widget<Text>(recommendedScore).data, isNot(previousScore));

      await tester.tap(find.text('Collection'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guts'));
      await tester.pumpAndSettle();
      expect(find.text('Modifier la carte'), findsOneWidget);
      expect(find.textContaining('Hypothèses théoriques'), findsNothing);

      final hp = find.widgetWithText(TextFormField, 'PV max');
      await tester.enterText(hp, '2000');
      final save = find.text('Enregistrer la carte');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('1438 ATK  ·  2000 PV'), findsOneWidget);
      await tester.tap(find.text('Simulation'));
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
    },
  );
  testWidgets('Changer d’équipe rétablit les attaques estimées', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    await store.save(
      store.state.copy(
        cards: [for (final card in store.state.cards) card.withOwnership(true)],
      ),
    );
    const multiplier = 1.5;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryProvider.overrideWith((ref) => store),
          opponentAttackMultiplierProvider.overrideWith((ref) => multiplier),
        ],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();

    final library = store.state;
    final enemyAttack = OwnedTeamOptimizer.referenceEnemyAttack(
      library.cards,
      library.raid,
      multiplier: multiplier,
    );
    List<Slider> attackSliders() => tester
        .widgetList<Slider>(find.byType(Slider))
        .where((slider) => slider.divisions == 120)
        .toList();
    void expectEstimates(Team team) {
      final order = library.combatTeam(team);
      final estimates = const OwnedTeamOptimizer().estimateAttacks(
        order,
        library.raid,
        enemyAttack: enemyAttack,
        synergies: library.synergies,
      );
      expect(attackSliders().map((slider) => slider.value), [
        for (final card in order) estimates[card.id]!.attacks,
      ]);
      expect(
        find.textContaining('référence · ${fmt(enemyAttack)} ATK'),
        findsOneWidget,
      );
    }

    final bleach = library.teams.first;
    final mixed = library.teams.last;
    expectEstimates(bleach);
    attackSliders().first.onChanged!(0);
    await tester.pumpAndSettle();
    expect(attackSliders().first.value, 0);

    final selector = find.widgetWithText(InputDecorator, 'Équipe');
    await tapVisible(tester, selector);
    await tapVisible(tester, find.text(mixed.name).last);
    expectEstimates(mixed);

    await tapVisible(tester, selector);
    await tapVisible(tester, find.text(bleach.name).last);
    expectEstimates(bleach);
  });
  testWidgets('Une variante locale remplace une carte et recalcule le palier', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();
    final slot = find.byKey(const ValueKey('simulation-slot-4'));
    expect(find.text('Bleach 5 · + 8 % ATK équipe'), findsOneWidget);
    await tester.ensureVisible(slot);
    await tester.tap(slot);
    await tester.pumpAndSettle();
    expect(find.text('Remplacer Kenpachi'), findsOneWidget);
    expect(find.text('Guts'), findsOneWidget);
    await tester.tap(find.text('Guts'));
    await tester.pumpAndSettle();
    expect(find.text('5. Guts'), findsWidgets);
    expect(find.text('Bleach 4 · + 5 % ATK équipe'), findsOneWidget);
    expect(store.state.teams.first.members.last, 'kenpachi');
  });

  testWidgets(
    'Cinq cartes peuvent être sélectionnées sans équipe enregistrée',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = LibraryStore(await SharedPreferences.getInstance());
      await store.save(const Library(teams: []));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [libraryProvider.overrideWith((ref) => store)],
          child: const RaidApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Équipe libre'), findsWidgets);
      expect(find.text('Ordre recommandé'), findsNothing);
      for (final (index, name) in [
        'Guts',
        'Ichigo',
        'Kenpachi',
        'Kisuke',
        'Yhwach',
      ].indexed) {
        final slot = find.byKey(ValueKey('simulation-slot-$index'));
        await tester.ensureVisible(slot);
        await tester.tap(slot);
        await tester.pumpAndSettle();
        final candidates = find.byType(ListTile);
        if (index > 0) {
          expect(
            find.descendant(of: candidates, matching: find.text('Guts')),
            findsNothing,
          );
        }
        final choice = find.descendant(
          of: candidates,
          matching: find.text(name),
        );
        await tester.scrollUntilVisible(
          choice.hitTestable(),
          100,
          scrollable: find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.tap(choice);
        await tester.pumpAndSettle();
      }
      expect(find.text('Ordre recommandé'), findsOneWidget);
      expect(find.text('Bleach 4 · + 5 % ATK équipe'), findsOneWidget);
      expect(store.state.teams, isEmpty);
    },
  );
  testWidgets(
    'Glisser une carte met à jour la position actuelle sans modifier l’équipe enregistrée',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = LibraryStore(await SharedPreferences.getInstance());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [libraryProvider.overrideWith((ref) => store)],
          child: const RaidApp(),
        ),
      );
      await tester.pumpAndSettle();
      String score(String key) =>
          tester.widget<Text>(find.byKey(ValueKey(key))).data!;
      final previous = score('current-score');
      final predicted = score('position-score-0');
      final recommended = score('recommended-score');
      expect(predicted, isNot(previous));

      final firstSlot = find.byKey(const ValueKey('simulation-slot-0'));
      final handle = find.byKey(const ValueKey('simulation-drag-yamamoto'));
      await tester.ensureVisible(handle);
      final destination = tester.getCenter(firstSlot).dy + 8;
      final start = tester.getCenter(handle);
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(Offset(start.dx, destination));
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: firstSlot, matching: find.text('1. Yamamoto')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(Row, '1re position'),
          matching: find.text('Actuelle'),
        ),
        findsOneWidget,
      );
      expect(score('current-score'), predicted);
      expect(score('recommended-score'), recommended);
      expect(store.state.teams.first.members.first, 'toshiro');

      final restore = find.text('Rétablir l’équipe enregistrée');
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: firstSlot, matching: find.text('1. Toshiro')),
        findsOneWidget,
      );
    },
  );

  testWidgets('Glisser un objet l’échange ou le transfère dans la simulation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    const assignments = {'toshiro': 'hyorinmaru', 'yamamoto': 'tengen-blades'};
    final team = store.state.teams.first.withItems(assignments);
    await store.save(
      store.state.copy(teams: [team, ...store.state.teams.skip(1)]),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();

    Finder itemSlot(String card) =>
        find.byKey(ValueKey('simulation-item-slot-$card'));
    Finder itemIn(String card, String name) =>
        find.descendant(of: itemSlot(card), matching: find.text(name));
    String score() =>
        tester.widget<Text>(find.byKey(const ValueKey('current-score'))).data!;

    Future<void> dragItem(String from, String to) async {
      final handle = find.byKey(ValueKey('simulation-item-drag-$from'));
      await tester.ensureVisible(itemSlot(to));
      await tester.ensureVisible(handle);
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(tester.getCenter(itemSlot(to)));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    final initialScore = score();
    final emptyCard = team.members.firstWhere(
      (card) => !assignments.containsKey(card),
    );
    expect(itemIn(emptyCard, 'Aucun objet'), findsOneWidget);

    await dragItem('toshiro', 'yamamoto');
    expect(itemIn('toshiro', 'Doubles lames de Tengen'), findsOneWidget);
    expect(itemIn('yamamoto', 'Hyōrinmaru'), findsOneWidget);
    expect(score(), isNot(initialScore));

    await dragItem('toshiro', emptyCard);
    expect(itemIn('toshiro', 'Aucun objet'), findsOneWidget);
    expect(itemIn(emptyCard, 'Doubles lames de Tengen'), findsOneWidget);
    final firstSlot = find.byKey(const ValueKey('simulation-slot-0'));
    expect(
      find.descendant(of: firstSlot, matching: find.text('1. Toshiro')),
      findsOneWidget,
    );
    expect(store.state.teams.first.itemIds, assignments);

    final restore = find.text('Rétablir l’équipe enregistrée');
    await tester.ensureVisible(restore);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(itemIn('toshiro', 'Hyōrinmaru'), findsOneWidget);
    expect(itemIn('yamamoto', 'Doubles lames de Tengen'), findsOneWidget);
    expect(itemIn(emptyCard, 'Aucun objet'), findsOneWidget);
    expect(score(), initialScore);
  });

  testWidgets('La recherche invite à marquer les cartes possédées', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trouver ma meilleure équipe'));
    await tester.pumpAndSettle();
    expect(
      find.text('Indique au moins cinq cartes possédées dans la collection.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ouvrir la collection'));
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('owned-guts'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(chip).selected, isTrue);
    expect(find.text('Modifier la carte'), findsNothing);
    expect(find.text('1 carte possédée sur 10'), findsOneWidget);
    final reloaded = LibraryStore(await SharedPreferences.getInstance());
    expect(
      reloaded.state.cards.firstWhere((card) => card.id == 'guts').owned,
      isTrue,
    );
    await tapVisible(tester, chip);
    expect(tester.widget<FilterChip>(chip).selected, isFalse);
    expect(find.text('0 cartes possédées sur 10'), findsOneWidget);
    await tester.tap(find.text('Simulation'));
    await tester.pumpAndSettle();
  });
  testWidgets('La recherche et son aperçu utilisent les valeurs automatiques', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    final members = store.state.teams.first.members;
    await store.save(
      store.state.copy(
        cards: [
          for (final card in store.state.cards)
            card.withOwnership(members.contains(card.id)),
        ],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();
    final score = find.byKey(const ValueKey('recommended-score'));
    final expected = tester.widget<Text>(score).data!;
    Slider slider(int divisions) => tester
        .widgetList<Slider>(find.byType(Slider))
        .firstWhere((slider) => slider.divisions == divisions);
    slider(120).onChanged!(0);
    slider(20).onChanged!(1);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(score).data, isNot(expected));

    Future<void> setMultiplier(String current, String next) async {
      await tapVisible(tester, find.text('ATK adverse · $current %'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Pourcentage de l’ATK moyenne'),
        next,
      );
      await tester.tap(find.text('Appliquer'));
      await tester.pump();
    }

    await setMultiplier('125', '105');
    await tester.pumpAndSettle();
    expect(find.text('ATK adverse · 105 %'), findsOneWidget);

    final search = find.text('Trouver ma meilleure équipe');
    await tester.ensureVisible(search);
    await tester.tap(search);
    await tester.pump();
    final opening = find.widgetWithText(
      OutlinedButton,
      'Ouverture de la recherche…',
    );
    expect(opening, findsOneWidget);
    expect(tester.widget<OutlinedButton>(opening).onPressed, isNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Comparaison des équipes…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    final open = find.text('Tester dans la simulation');
    Future<void> waitForRecommendation() async {
      await tester.runAsync(() async {
        for (
          var attempts = 0;
          attempts < 100 && open.evaluate().isEmpty;
          attempts++
        ) {
          await tester.pump(const Duration(milliseconds: 20));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
    }

    await waitForRecommendation();
    expect(find.text('ATK adverse · 105 %'), findsOneWidget);
    final precision = find.widgetWithText(
      FilterChip,
      'Recherche plus précise (plus lente)',
    );
    expect(tester.widget<FilterChip>(precision).selected, isFalse);
    await tester.ensureVisible(precision);
    await tester.tap(precision);
    await tester.pump();
    expect(tester.widget<FilterChip>(precision).selected, isTrue);
    await waitForRecommendation();
    await tester.ensureVisible(precision);
    await tester.tap(precision);
    await tester.pump();
    expect(tester.widget<FilterChip>(precision).selected, isFalse);
    await waitForRecommendation();
    expect(find.text('$expected dégâts estimés'), findsNothing);
    await setMultiplier('105', '125');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Comparaison des équipes…'), findsOneWidget);
    await waitForRecommendation();
    expect(find.text('$expected dégâts estimés'), findsOneWidget);
    await tapVisible(tester, open);
    expect(find.text('ATK adverse · 125 %'), findsOneWidget);
    expect(tester.widget<Text>(score).data, expected);
    expect(slider(120).value, greaterThan(0));
    expect(slider(20).value, .5);

    await store.setItemOwned('tengen-blades', true);
    await tester.pumpAndSettle();
    await tester.ensureVisible(search);
    await tester.tap(search);
    await waitForRecommendation();
    final blades = find.text('Doubles lames de Tengen');
    expect(blades, findsOneWidget);
    expect(find.text('Objets équipés 1/1'), findsOneWidget);
    final fillEquipment = find.ancestor(
      of: find.text('Remplir les emplacements d’objets'),
      matching: find.byType(FilterChip),
    );
    expect(tester.widget<FilterChip>(fillEquipment).selected, isTrue);
    final equippedScore = tester
        .widget<Text>(find.byKey(const ValueKey('owned-score')))
        .data!;
    await tapVisible(tester, open);
    expect(
      equippedScore,
      '${tester.widget<Text>(find.byKey(const ValueKey('current-score'))).data} dégâts estimés',
    );
    expect(blades, findsNWidgets(2));
    expect(
      find.descendant(of: find.byType(DragTarget<String>), matching: blades),
      findsOneWidget,
    );

    await tester.ensureVisible(search);
    await tester.tap(search);
    await waitForRecommendation();
    final unequipped = find.text('Sans équipement');
    await tester.ensureVisible(unequipped);
    await tester.tap(unequipped);
    await tester.pump();
    await waitForRecommendation();
    expect(blades, findsNothing);
    expect(fillEquipment, findsNothing);
    expect(find.text('$expected dégâts estimés'), findsOneWidget);
    await tester.tap(find.text('Avec équipement'));
    await tester.pump();
    expect(blades, findsOneWidget);
    expect(find.text('Comparaison des équipes…'), findsNothing);
    await tester.tap(unequipped);
    await tester.pump();
    expect(blades, findsNothing);
    expect(find.text('$expected dégâts estimés'), findsOneWidget);
    await tapVisible(tester, open);
    expect(blades, findsNothing);
    expect(store.state.item('tengen-blades')!.owned, isTrue);
  });
  testWidgets('L’ordre de combat reste lisible sur un écran étroit', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final library = LibraryStore(await SharedPreferences.getInstance()).state;
    final team = library.teams.first.withItems({'yamamoto': 'tengen-blades'});

    await tester.pumpWidget(
      MaterialApp(
        theme: raidTheme,
        home: Scaffold(
          body: TeamEditor(library.cards, team, items: library.items),
        ),
      ),
    );

    final firstTile = find.descendant(
      of: find.byKey(const ValueKey('toshiro')),
      matching: find.byType(ListTile),
    );
    final secondTile = find.descendant(
      of: find.byKey(const ValueKey('yamamoto')),
      matching: find.byType(ListTile),
    );
    final name = find.text('2. Yamamoto');
    final item = find.text('Objet · Doubles lames de Tengen');
    final handle = find.byTooltip('Déplacer Yamamoto');

    expect(
      tester.getTopLeft(secondTile).dy - tester.getBottomLeft(firstTile).dy,
      8,
    );
    expect(tester.getSize(name).width, greaterThanOrEqualTo(120));
    expect(tester.getSize(item).width, tester.getSize(name).width);
    expect(tester.getSize(handle), const Size.square(kMinInteractiveDimension));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Créer un objet, l’équiper et tester un lieu dans Simulation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    await store.save(
      store.state.copy(
        locations: const [
          LoadoutBonus('dojo', 'Dojo de test', [
            Ability('Bonus de zone', Trigger.active, [
              Effect(Kind.attack, value: .5),
            ]),
          ]),
        ],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tapText(String label, {bool scroll = false}) async {
      final target = find.text(label);
      if (scroll) await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapText('Collection');
    expect(find.widgetWithText(Tab, 'Personnages'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Objets'));
    await tester.pumpAndSettle();
    await tapText('Créer un objet');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nom'),
      'Épée de test',
    );
    await tapText('Ajouter une capacité', scroll: true);
    await tapText('Configuration avancée');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nom'),
      'Tranchant',
    );
    await tapText('Ajouter un effet', scroll: true);
    await tapText('Enregistrer l’effet', scroll: true);
    await tapText('Enregistrer la capacité', scroll: true);
    await tapText('Enregistrer l’objet', scroll: true);
    final sword = store.state.items.singleWhere(
      (item) => item.name == 'Épée de test',
    );

    await tester.tap(find.widgetWithText(Tab, 'Lieux'));
    await tester.pumpAndSettle();
    expect(find.text('Dojo de test'), findsOneWidget);

    await tapText('Équipes');
    await tester.tap(find.byTooltip('Actions pour Escouade Bleach'));
    await tester.pumpAndSettle();
    await tapText('Modifier');
    await tapText('1. Toshiro', scroll: true);
    final swordChoice = find.text('Épée de test').hitTestable();
    await tester.scrollUntilVisible(
      swordChoice,
      100,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(swordChoice);
    await tester.pumpAndSettle();
    await tapText('Aucun lieu', scroll: true);
    await tapText('Dojo de test');
    await tapText('Enregistrer l’équipe', scroll: true);
    final reloaded = LibraryStore(await SharedPreferences.getInstance());
    final savedItem = sword.id;
    expect(reloaded.state.teams.first.locationId, 'dojo');
    expect(reloaded.state.teams.first.itemIds, {'toshiro': savedItem});
    expect(reloaded.state.teams.last.itemIds, isEmpty);

    await tapText('Simulation');
    final score = find.byKey(const ValueKey('recommended-score'));
    final previousScore = tester.widget<Text>(score).data;
    final equip = find.byTooltip('Objet de Toshiro');
    await tester.ensureVisible(equip);
    await tester.tap(equip);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Aucun objet'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(score).data, isNot(previousScore));
    expect(store.state.teams.first.itemIds, {'toshiro': savedItem});
  });
  testWidgets(
    'Le catalogue sauvegarde un critique valide et empêche de dépasser 35 %',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = LibraryStore(await SharedPreferences.getInstance());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [libraryProvider.overrideWith((ref) => store)],
          child: const RaidApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collection'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guts'));
      await tester.pumpAndSettle();

      final add = find.text('Ajouter une capacité');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text('Coup critique'), findsOneWidget);
      final chance = find.widgetWithText(
        TextFormField,
        'Chances d’activation (%) · max 35',
      );
      await tester.enterText(chance, '36');
      await tester.tap(find.text('Enregistrer la capacité'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Valeur entre'), findsOneWidget);

      await tester.enterText(chance, '17,5');
      await tester.tap(find.text('Enregistrer la capacité'));
      await tester.pumpAndSettle();
      final save = find.text('Enregistrer la carte');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final ability = store.state.cards
          .firstWhere((f) => f.id == 'guts')
          .abilities
          .last;
      expect(ability.name, 'Coup critique');
      expect(ability.chance, .175);
    },
  );

  testWidgets('Le menu de ciblage de l’étourdissement conserve le choix', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Collection').first);
    await tapVisible(tester, find.text('Guts'));
    await tapVisible(tester, find.text('Ajouter une capacité'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Type de capacité'),
      'étourdissement à l’entrée',
    );
    await tester.pumpAndSettle();
    final entry = find.text('Étourdissement à l’entrée');
    await tapVisible(tester, entry);

    final targetMenu = find.widgetWithText(
      DropdownButton<double>,
      'Actif adverse',
    );
    expect(targetMenu, findsOneWidget);
    expect(find.textContaining('Cible · 0'), findsNothing);
    await tapVisible(tester, targetMenu);
    await tapVisible(tester, find.text('Toute l’équipe adverse').last);
    await tapVisible(tester, find.text('Enregistrer la capacité'));
    await tapVisible(tester, find.text('Enregistrer la carte'));

    final ability = store.state.cards
        .firstWhere((f) => f.id == 'guts')
        .abilities
        .last;
    expect(ability.catalogValues['target'], 1);
    expect(
      ability.effects.singleWhere((e) => e.target == Target.others).chance,
      1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Un univers saisi est sauvegardé et proposé dans les fiches', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = LibraryStore(preferences);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('Collection').first);
    await tapVisible(tester, find.text('Guts'));
    final world = find.widgetWithText(TextFormField, 'Univers');
    await tester.enterText(world, '  Gundam  ');
    await tapVisible(tester, find.text('Enregistrer la carte'));
    expect(store.state.cards.firstWhere((f) => f.id == 'guts').world, 'Gundam');

    await tapVisible(tester, find.text('Guts'));
    final worlds = find.byTooltip('Choisir un univers existant');
    await tapVisible(tester, worlds);
    await tapVisible(tester, find.text('Berserk').last);
    await tapVisible(tester, find.text('Enregistrer la carte'));
    expect(LibraryStore(preferences).state.worlds, contains('Gundam'));

    await tapVisible(tester, find.text('Ajouter une carte'));
    await tester.enterText(world, 'ble');
    await tester.pumpAndSettle();
    expect(find.text('Bleach'), findsOneWidget);
    expect(find.text('Gundam'), findsNothing);
    await tester.enterText(world, 'gUn');
    await tester.pumpAndSettle();
    expect(find.text('Bleach'), findsNothing);
    await tapVisible(tester, find.text('Gundam'));
    expect(tester.widget<TextFormField>(world).controller!.text, 'Gundam');
  });

  testWidgets('Les réglages, filtres et actions sont espacés sur mobile', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();

    final navigation = find.byType(NavigationBar);
    await tapVisible(
      tester,
      find.descendant(of: navigation, matching: find.text('Simulation')),
    );
    final opponent = find.widgetWithText(OutlinedButton, 'ATK adverse · 125 %');
    final team = find.widgetWithText(InputDecorator, 'Équipe');
    expect(
      tester.getTopLeft(team).dy - tester.getBottomLeft(opponent).dy,
      greaterThanOrEqualTo(12),
    );
    await tapVisible(tester, find.text('Trouver ma meilleure équipe'));
    final equipment = find.byType(SegmentedButton<bool>);
    final location = find.widgetWithText(InputDecorator, 'Lieu de l’équipe');
    expect(
      tester.getTopLeft(equipment).dy - tester.getBottomLeft(opponent).dy,
      greaterThanOrEqualTo(12),
    );
    expect(
      tester.getTopLeft(location).dy - tester.getBottomLeft(equipment).dy,
      greaterThanOrEqualTo(16),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapVisible(
      tester,
      find.descendant(of: navigation, matching: find.text('Collection')),
    );
    final filters = find.widgetWithText(ListTile, 'Filtres et tri');
    await tapVisible(tester, filters);
    final universe = find.widgetWithText(InputDecorator, 'Univers').first;
    final universeLabel = find.descendant(
      of: universe,
      matching: find.text('Univers'),
    );
    final capacity = find.widgetWithText(TextField, 'Capacité');
    expect(
      tester.getTopLeft(universe).dy - tester.getBottomLeft(filters).dy,
      greaterThanOrEqualTo(12),
    );
    expect(
      tester.getTopLeft(universeLabel).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(filters).dy),
    );
    expect(
      tester.getTopLeft(capacity).dy,
      greaterThan(tester.getBottomLeft(universe).dy),
    );

    await tapVisible(tester, find.text('Yamamoto'));
    final burn = find.widgetWithText(ListTile, 'Brûlure');
    final area = find.widgetWithText(ListTile, 'Attaque de zone');
    await tester.ensureVisible(area);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(area).dy - tester.getBottomLeft(burn).dy,
      greaterThanOrEqualTo(10),
    );
    await tapVisible(tester, find.text('Ajouter une capacité'));
    final save = find.widgetWithText(FilledButton, 'Enregistrer la capacité');
    final advanced = find.widgetWithText(
      OutlinedButton,
      'Configuration avancée',
    );
    expect(
      tester.getTopLeft(advanced).dy - tester.getBottomLeft(save).dy,
      greaterThanOrEqualTo(12),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapVisible(
      tester,
      find.descendant(of: navigation, matching: find.text('Équipes')),
    );
    final second = find.widgetWithText(ListTile, '3 cartes du même univers');
    await tester.ensureVisible(second);
    await tester.pumpAndSettle();
    final first = find.widgetWithText(ListTile, '2 cartes du même univers');
    expect(
      tester.getTopLeft(second).dy - tester.getBottomLeft(first).dy,
      greaterThanOrEqualTo(10),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Une capacité incomplète peut recevoir une réduction d’ATK', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryStore(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWith((ref) => store)],
        child: const RaidApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('Collection').first);
    await tapVisible(tester, find.text('Guts'));
    await tapVisible(tester, find.text('Ajouter une capacité'));
    final catalog = find.widgetWithText(TextField, 'Type de capacité');
    await tester.enterText(catalog, 'réduction des soins');
    await tester.pumpAndSettle();
    expect(find.text('Poison'), findsNothing);
    await tapVisible(tester, find.text('Réduction des soins adverses'));
    expect(find.text('Ajouter à la fiche'), findsOneWidget);
    await tapVisible(tester, find.text('Configuration avancée'));
    await tapVisible(tester, find.text('Ajouter un effet'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Type'),
      "reduction d'atk",
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Réduction d’ATK'));
    expect(find.text('Adversaire actif'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Réduction d’ATK (%)'),
      '35,5',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Durée (0 = permanent)'),
      '2',
    );
    await tapVisible(tester, find.text('Enregistrer l’effet'));
    await tapVisible(tester, find.text('Enregistrer la capacité'));
    await tapVisible(tester, find.text('Enregistrer la carte'));
    final fighter = store.state.cards.firstWhere((f) => f.id == 'guts');
    expect(fighter.abilities.last.name, 'Réduction des soins adverses');
    final effect = fighter.abilities.last.effects.single;
    expect(effect.kind, Kind.attackDown);
    expect(effect.target, Target.enemy);
    expect(effect.value, .355);
    expect(effect.turns, 2);
  });
}

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}
