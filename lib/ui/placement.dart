import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/library.dart';
import '../domain/models.dart';
import '../domain/placement.dart';
import '../domain/recommendation.dart';
import 'common.dart';
import 'opponent_attack.dart';
import 'teams.dart' show SynergySummary, pickTeamCard, pickTeamItem;

final _team = StateProvider<String?>((ref) => null);
final _drafts = StateProvider<Map<String, List<String?>>>((ref) => {});
final _locations = StateProvider<Map<String, String?>>((ref) => {});
final _itemEdits = StateProvider<Map<String, Map<String, String>>>((ref) => {});
final _moved = StateProvider<Map<String, String>>((ref) => {});
final _attacks = StateProvider<Map<String, double>>((ref) => {});
final _transformed = StateProvider<Map<String, double>>((ref) => {});

const _recommendedId = ':owned-team';
final _recommended =
    StateProvider<(OwnedTeamRecommendation, String?, Map<String, String>)?>(
      (ref) => null,
    );
void _resetCombatEdits(WidgetRef ref) {
  ref.read(_attacks.notifier).state = {};
  ref.read(_transformed.notifier).state = {};
}

void loadOwnedRecommendation(
  WidgetRef ref,
  OwnedTeamRecommendation result, {
  String? locationId,
  Map<String, String> itemIds = const {},
}) {
  ref.read(_recommended.notifier).state = (result, locationId, itemIds);
  ref
      .read(_itemEdits.notifier)
      .update((state) => {...state}..remove(_recommendedId));
  ref
      .read(_locations.notifier)
      .update((state) => {...state}..remove(_recommendedId));
  _resetCombatEdits(ref);
  ref
      .read(_drafts.notifier)
      .update((state) => {...state}..remove(_recommendedId));
  ref
      .read(_moved.notifier)
      .update((state) => {...state}..remove(_recommendedId));
  ref.read(_team.notifier).state = _recommendedId;
}

const _engine = PlacementEngine();
const _baseColor = Color(0xff5798b5);
const _personalColor = Color(0xffbca3ff);
const _areaColor = Color(0xffefb36d);
const _collectiveColor = Color(0xff70edbf);

class _OpenRecommendationButton extends StatefulWidget {
  const _OpenRecommendationButton({
    required this.locationId,
    required this.currentOrder,
  });

  final String? locationId;
  final List<String> currentOrder;

  @override
  State<_OpenRecommendationButton> createState() =>
      _OpenRecommendationButtonState();
}

class _OpenRecommendationButtonState extends State<_OpenRecommendationButton> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final location = widget.locationId;
      unawaited(
        context.push<void>(
          Uri(
            path: '/recommendation',
            queryParameters: location == null ? null : {'lieu': location},
          ).toString(),
          extra: widget.currentOrder,
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: _opening
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.auto_awesome_rounded),
    label: Text(
      _opening ? 'Ouverture de la recherche…' : 'Trouver ma meilleure équipe',
    ),
    onPressed: _opening ? null : _open,
  );
}

class PlacementScreen extends ConsumerWidget {
  const PlacementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final referenceMultiplier = ref.watch(opponentAttackMultiplierProvider);
    final teams = library.teams;
    final selectedTeamId = ref.watch(_team);
    final recommendationDraft = ref.watch(_recommended);
    final recommended = recommendationDraft?.$1;
    final usingRecommendation =
        selectedTeamId == _recommendedId && recommended != null;
    final source = selectedTeamId == '' || usingRecommendation
        ? null
        : teams.where((t) => t.id == selectedTeamId).firstOrNull ??
              teams.firstOrNull;
    final teamId = usingRecommendation ? _recommendedId : source?.id ?? '';
    final locationEdits = ref.watch(_locations);
    final initialLocation = usingRecommendation
        ? recommendationDraft?.$2
        : source?.locationId;
    final locationId = library
        .location(
          locationEdits.containsKey(teamId)
              ? locationEdits[teamId]
              : initialLocation,
        )
        ?.id;
    final drafts = ref.watch(_drafts);
    final saved =
        drafts[teamId] ??
        (usingRecommendation
            ? recommended.placement.order.map((card) => card.id).toList()
            : source?.members) ??
        const [];
    final byId = {for (final card in library.cards) card.id: card};
    final slots = List<Fighter?>.generate(
      5,
      (position) => position < saved.length ? byId[saved[position]] : null,
    );
    final lineup = slots.whereType<Fighter>().toList();
    final itemEdits = ref.watch(_itemEdits);
    final baseItems =
        itemEdits[teamId] ??
        (usingRecommendation ? recommendationDraft?.$3 : source?.itemIds) ??
        const <String, String>{};
    final equippedItems = {
      for (final card in lineup) card.id: ?library.item(baseItems[card.id]),
    };
    final itemIds = equippedItems.map(
      (cardId, item) => MapEntry(cardId, item.id),
    );
    final complete = lineup.length == slots.length;
    final selectedCard = ref.watch(_moved)[teamId];
    final fighter =
        lineup.where((f) => f.id == selectedCard).firstOrNull ??
        lineup.where(_engine.hasTimedAura).firstOrNull ??
        lineup.firstOrNull;
    final available =
        library.cards.where((card) => !lineup.contains(card)).toList()..sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
    void saveOrder(List<String?> ids) {
      ref.read(_drafts.notifier).update((state) => {...state, teamId: ids});
    }

    void reorder(int from, int to) {
      final destination = to > from ? to - 1 : to;
      if (destination == from) return;
      final ids = slots.map((card) => card?.id).toList();
      ids.insert(destination, ids.removeAt(from));
      saveOrder(ids);
      if (fighter != null) {
        ref
            .read(_moved.notifier)
            .update((state) => {...state, teamId: fighter.id});
      }
    }

    void saveItems(Map<String, String> items) {
      ref
          .read(_itemEdits.notifier)
          .update((state) => {...state, teamId: items});
    }

    void swapItems(String from, String to) {
      final current = ref.read(_itemEdits)[teamId] ?? itemIds;
      final movedItem = current[from];
      final targetItem = current[to];
      if (movedItem == null || movedItem == targetItem) return;
      final updated = {...current, to: movedItem}..remove(from);
      if (targetItem != null) updated[from] = targetItem;
      saveItems(updated);
    }

    Future<void> equip(Fighter card) async {
      final picked = await pickTeamItem(
        context,
        card,
        library.items,
        itemIds[card.id],
      );
      if (!context.mounted || picked == null) return;
      final updated = {...itemIds}..remove(card.id);
      if (picked.isNotEmpty) updated[card.id] = picked;
      saveItems(updated);
    }

    Future<void> choose(int position) async {
      final previous = slots[position];
      final picked = await pickTeamCard(
        context,
        available,
        title: previous == null
            ? 'Ajouter une carte en ${ordinal(position)} position'
            : 'Remplacer ${previous.name}',
      );
      if (!context.mounted || picked == null) return;
      final ids = slots.map((card) => card?.id).toList();
      ids[position] = picked.id;
      saveOrder(ids);
      if (previous != null && itemIds.containsKey(previous.id)) {
        saveItems({...itemIds}..remove(previous.id));
      }
      if (previous == fighter) {
        ref
            .read(_moved.notifier)
            .update((state) => {...state, teamId: picked.id});
      }
    }

    final setup = Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final teamSelector = Choice(
                'Équipe',
                teamId,
                {
                  '': 'Équipe libre',
                  if (recommended != null) _recommendedId: 'Équipe recommandée',
                  for (final team in teams) team.id: team.name,
                },
                (value) {
                  if (value == null || value == teamId) return;
                  _resetCombatEdits(ref);
                  ref.read(_team.notifier).state = value;
                },
              );
              if (!complete) return teamSelector;
              final cardSelector = Choice(
                'Carte à déplacer',
                fighter!.id,
                {for (final card in lineup) card.id: card.name},
                (value) {
                  if (value != null) {
                    ref
                        .read(_moved.notifier)
                        .update((state) => {...state, teamId: value});
                  }
                },
              );
              return constraints.maxWidth >= 500
                  ? Row(
                      children: [
                        Expanded(child: teamSelector),
                        const SizedBox(width: 12),
                        Expanded(child: cardSelector),
                      ],
                    )
                  : Column(children: [teamSelector, cardSelector]);
            },
          ),
          if (library.locations.isNotEmpty)
            LoadoutChoice(
              'Lieu de l’équipe',
              'Aucun lieu',
              locationId,
              library.locations,
              (value) => ref
                  .read(_locations.notifier)
                  .update((state) => {...state, teamId: value}),
            ),
          if (lineup.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                lineup.length > 1 && equippedItems.isNotEmpty
                    ? 'Maintiens une poignée pour déplacer une carte ou glisser un objet vers un autre personnage.'
                    : 'Maintiens la poignée puis fais glisser la carte.',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ),
          ReorderableListView.builder(
            shrinkWrap: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: slots.length,
            onReorder: reorder,
            itemBuilder: (context, position) {
              final card = slots[position];
              final action = card == null
                  ? 'Ajouter une carte en ${ordinal(position)} position'
                  : 'Remplacer ${card.name}';
              return Padding(
                key: ValueKey((card?.id, card == null ? position : null)),
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: ListTile(
                        key: ValueKey('simulation-slot-$position'),
                        contentPadding: const EdgeInsets.only(
                          left: 10,
                          right: 4,
                        ),
                        dense: true,
                        minTileHeight: 48,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        tileColor: ink,
                        title: Text(
                          '${position + 1}. ${card?.name ?? 'Ajouter une carte'}',
                        ),
                        onTap: available.isEmpty
                            ? null
                            : () => choose(position),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (available.isNotEmpty)
                              Tooltip(
                                message: action,
                                child: Icon(
                                  card == null
                                      ? Icons.add
                                      : Icons.swap_horiz_rounded,
                                  size: 18,
                                ),
                              ),
                            if (card != null)
                              ReorderableDelayedDragStartListener(
                                key: ValueKey('simulation-drag-${card.id}'),
                                index: position,
                                child: _DragHandle('Déplacer ${card.name}'),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (card != null && library.items.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Expanded(
                        child: _SimulationItemSlot(
                          card: card,
                          item: equippedItems[card.id],
                          canDrag: lineup.length > 1,
                          onEquip: () => equip(card),
                          onDrop: (from) => swapItems(from, card.id),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          if (complete)
            SynergySummary(lineup, library.synergies)
          else
            const Text(
              'Choisis cinq cartes distinctes pour comparer les placements.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          if (drafts.containsKey(teamId) ||
              locationEdits.containsKey(teamId) ||
              itemEdits.containsKey(teamId))
            TextButton.icon(
              onPressed: () {
                ref
                    .read(_drafts.notifier)
                    .update((state) => {...state}..remove(teamId));
                ref
                    .read(_locations.notifier)
                    .update((state) => {...state}..remove(teamId));
                ref
                    .read(_itemEdits.notifier)
                    .update((state) => {...state}..remove(teamId));
                ref
                    .read(_moved.notifier)
                    .update((state) => {...state}..remove(teamId));
              },
              icon: const Icon(Icons.restart_alt, size: 17),
              label: Text(
                usingRecommendation
                    ? 'Rétablir l’équipe recommandée'
                    : source == null
                    ? 'Vider l’équipe libre'
                    : 'Rétablir l’équipe enregistrée',
              ),
            ),
        ],
      ),
    );
    final heading = Heading(
      'Simulateur de placement',
      'Déplacez une carte et comparez les dégâts moyens de chaque ordre.',
      action: _OpenRecommendationButton(
        locationId: locationId,
        currentOrder: complete
            ? lineup.map((card) => card.id).toList()
            : const [],
      ),
    );
    final opponent = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: OpponentAttackButton(library.raid.enemyAttack),
      ),
    );
    if (!complete) return PageBody(children: [heading, opponent, setup]);
    final attacks = ref.watch(_attacks);
    final transformed = ref.watch(_transformed);
    final owned = library.cards.where((card) => card.owned);
    final enemyAttack = OwnedTeamOptimizer.referenceEnemyAttack(
      owned.isNotEmpty ? owned : lineup,
      library.raid,
      multiplier: referenceMultiplier,
    );
    final combatLineup = library.combatLineup(
      lineup,
      locationId: locationId,
      itemIds: itemIds,
    );
    final usedTransformations = {
      for (final f in combatLineup.where(_engine.transforms))
        f.id: transformed[f.id] ?? OwnedTeamOptimizer.transformationShare,
    };
    PlacementForecast forecastForOrder(List<Fighter> order) {
      final estimated = const OwnedTeamOptimizer().estimateAttacks(
        order,
        library.raid,
        enemyAttack: enemyAttack,
        synergies: library.synergies,
        transformed: usedTransformations,
      );
      return (
        attacks: {
          for (final card in order)
            card.id: attacks[card.id] ?? estimated[card.id]!.attacks,
        },
        thresholdUptimes: estimated.map(
          (id, value) => MapEntry(id, value.thresholdUptimes),
        ),
        reserveHealing: estimated.values.fold(
          0.0,
          (sum, e) => sum + e.reserveHealing,
        ),
      );
    }

    final reserveHealers = enemyAttack > 0
        ? _engine.reserveHealers(lineup, library.raid)
        : const <String>{};
    final usedAttacks = forecastForOrder(combatLineup).attacks;
    final results = _engine.compare(
      combatLineup,
      fighter!.id,
      forecastForOrder: forecastForOrder,
      reserveHealers: reserveHealers,
      transformed: usedTransformations,
      synergies: library.synergies,
      enemyHp: library.raid.enemyHp ?? max(1.0, enemyAttack),
      raid: library.raid,
    );
    final original = lineup.indexOf(fighter);
    final recommendation = _engine.bestOrder(
      combatLineup,
      forecastForOrder: forecastForOrder,
      reserveHealers: reserveHealers,
      transformed: usedTransformations,
      synergies: library.synergies,
      enemyHp: library.raid.enemyHp ?? max(1.0, enemyAttack),
      raid: library.raid,
    );

    final inputs = Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: _PanelTitle('Attaques moyennes', Icons.tune_rounded),
              ),
              IconButton(
                tooltip: 'Réinitialiser les curseurs de cette équipe',
                onPressed: () => _resetCombatEdits(ref),
                icon: const Icon(Icons.restart_alt_rounded, size: 20),
              ),
            ],
          ),
          Text(
            'Adversaire de référence · ${fmt(enemyAttack)} ATK · ${fmt(CombatRules.hitDamage(enemyAttack))} dégâts par coup',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          for (final f in lineup) ...[
            _SliderRow(
              label: f.name,
              value: usedAttacks[f.id]!,
              maxValue: OwnedTeamOptimizer.maxAttacks,
              divisions: 120,
              reading: fmt(usedAttacks[f.id]!),
              onChanged: (value) => ref
                  .read(_attacks.notifier)
                  .update((state) => {...state, f.id: value}),
            ),
            if (usedTransformations.containsKey(f.id))
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: _SliderRow(
                  label: 'Après transformation',
                  semanticLabel: 'Attaques de ${f.name} après transformation',
                  value: usedTransformations[f.id]!,
                  maxValue: 1,
                  divisions: 20,
                  reading: pct(usedTransformations[f.id]!),
                  accent: _personalColor,
                  onChanged: (value) => ref
                      .read(_transformed.notifier)
                      .update((state) => {...state, f.id: value}),
                ),
              ),
            if (f != lineup.last) const SizedBox(height: 8),
          ],
        ],
      ),
    );

    final ranking = _PlacementResults(
      fighter: fighter,
      results: results,
      original: original,
    );
    return PageBody(
      children: [
        heading,
        opponent,
        setup,
        const SizedBox(height: 16),
        _TeamRecommendation(
          recommendation.best,
          compared: recommendation.evaluated,
          tied: recommendation.tied,
          current: results[original],
          equippedItems: equippedItems,
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth >= 795
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 4, child: inputs),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: ranking),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [inputs, const SizedBox(height: 16), ranking],
                ),
        ),
        const SizedBox(height: 12),
        Text(
          'Une attaque de base inflige ${pct(CombatRules.attackShare)} de l’ATK. '
          'La zone est estimée avec ${library.raid.enemies} ennemis au départ et une cible de moins par position. '
          'Les brûlures sont comptées dans les bonus personnels. '
          'Une aura de réserve s’applique jusqu’à la dernière attaque de sa carte.',
          style: TextStyle(color: muted, fontSize: 12, height: 1.5),
        ),
      ],
    );
  }
}

class _SimulationItemSlot extends StatelessWidget {
  const _SimulationItemSlot({
    required this.card,
    required this.item,
    required this.canDrag,
    required this.onEquip,
    required this.onDrop,
  });

  final Fighter card;
  final LoadoutBonus? item;
  final bool canDrag;
  final VoidCallback onEquip;
  final ValueChanged<String> onDrop;

  @override
  Widget build(BuildContext context) {
    final name = item?.name;
    return DragTarget<String>(
      key: ValueKey('simulation-item-slot-${card.id}'),
      onWillAcceptWithDetails: (details) => details.data != card.id,
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (context, candidates, rejected) {
        final highlighted = candidates.isNotEmpty;
        final borderRadius = BorderRadius.circular(8);
        return Material(
          color: highlighted ? const Color(0xff1a3a34) : ink,
          shape: RoundedRectangleBorder(
            borderRadius: borderRadius,
            side: BorderSide(color: highlighted ? mint : line),
          ),
          child: Tooltip(
            message: 'Objet de ${card.name}',
            child: InkWell(
              borderRadius: borderRadius,
              onTap: onEquip,
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 38),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: name == null
                              ? const Text(
                                  'Aucun objet',
                                  style: TextStyle(color: muted, fontSize: 12),
                                )
                              : EquippedItemLabel(name),
                        ),
                      ),
                    ),
                  ),
                  if (name != null && canDrag)
                    LongPressDraggable<String>(
                      key: ValueKey('simulation-item-drag-${card.id}'),
                      data: card.id,
                      maxSimultaneousDrags: 1,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      feedback: Material(
                        color: panel,
                        borderRadius: borderRadius,
                        elevation: 6,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: EquippedItemLabel(name),
                          ),
                        ),
                      ),
                      child: _DragHandle('Déplacer $name'),
                    )
                  else
                    const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: const MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: SizedBox(
        width: 36,
        height: 48,
        child: Icon(Icons.drag_handle_rounded, size: 20),
      ),
    ),
  );
}

class _TeamRecommendation extends StatelessWidget {
  const _TeamRecommendation(
    this.best, {
    required this.compared,
    required this.tied,
    required this.current,
    required this.equippedItems,
  });

  final PlacementEstimate best;
  final int compared, tied;
  final PlacementEstimate current;
  final Map<String, LoadoutBonus> equippedItems;

  @override
  Widget build(BuildContext context) {
    final comparison = _placementDifference(best, current);
    return Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: _PanelTitle('Ordre recommandé', Icons.insights_rounded),
              ),
              Text(
                placementScore(best.total),
                key: const ValueKey('recommended-score'),
                style: const TextStyle(
                  color: mint,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(child: Text('Dégâts estimés de l’ordre actuel')),
              Text(
                placementScore(current.total),
                key: const ValueKey('current-score'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final (position, fighter) in best.order.indexed)
                _NamePill(
                  fighter,
                  selected: false,
                  prefix: '${position + 1}. ',
                  itemName: equippedItems[fighter.id]?.name,
                ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            '$compared ordres comparés · $comparison${tied > 1 ? ' · $tied ordres à égalité' : ''}',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.maxValue,
    required this.divisions,
    required this.reading,
    required this.onChanged,
    this.semanticLabel,
    this.accent = mint,
  });
  final String label, reading;
  final String? semanticLabel;
  final double value, maxValue;
  final int divisions;
  final ValueChanged<double> onChanged;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: semanticLabel == null ? null : muted,
                fontSize: semanticLabel == null ? 14 : 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            reading,
            style: TextStyle(
              color: accent,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      Semantics(
        label: semanticLabel ?? 'Attaques moyennes de $label',
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 5,
            activeTrackColor: accent,
            inactiveTrackColor: line,
            thumbColor: accent,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ),
          child: Slider(
            value: value,
            max: maxValue,
            divisions: divisions,
            label: reading,
            onChanged: onChanged,
          ),
        ),
      ),
    ],
  );
}

class _PlacementResults extends StatelessWidget {
  const _PlacementResults({
    required this.fighter,
    required this.results,
    required this.original,
  });
  final Fighter fighter;
  final List<PlacementEstimate> results;
  final int original;

  @override
  Widget build(BuildContext context) {
    final scale = results
        .map(
          (entry) =>
              entry.base +
              max(0.0, entry.personal) +
              entry.area +
              max(0.0, entry.collective),
        )
        .reduce(max);
    final preferred = results.reduce(
      (a, b) => PlacementEngine.compareEstimates(a, b) <= 0 ? a : b,
    );
    final current = results[original];
    final best = [
      for (final (position, entry) in results.indexed)
        if (PlacementEngine.compareEstimates(preferred, entry) == 0) position,
    ];
    final equal = best.length == results.length;
    final suggestion = equal
        ? 'Tous les placements se valent'
        : best.length == 1
        ? '${fighter.name} en ${ordinal(best.single)} position'
        : 'Meilleures positions pour ${fighter.name}';
    return Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PanelTitle('Résultats par position', Icons.bar_chart_rounded),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xff142c2c),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: const Color(0xff28524a)),
            ),
            child: Row(
              children: [
                const Icon(Icons.insights_rounded, color: mint, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        suggestion,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: mint,
                        ),
                      ),
                      if (!equal)
                        Text(
                          _placementDifference(preferred, current),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Wrap(
            spacing: 13,
            runSpacing: 6,
            children: [
              _LegendItem(_baseColor, 'Dégâts de base'),
              _LegendItem(_personalColor, 'Bonus personnels'),
              _LegendItem(_areaColor, 'Zone'),
              _LegendItem(_collectiveColor, 'Bonus collectifs'),
            ],
          ),
          const SizedBox(height: 6),
          for (final (position, entry) in results.indexed)
            _ResultRow(
              entry,
              position: position,
              scale: scale,
              moved: fighter,
              best: !equal && best.contains(position),
              original: position == original,
            ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow(
    this.entry, {
    required this.position,
    required this.scale,
    required this.moved,
    required this.best,
    required this.original,
  });
  final PlacementEstimate entry;
  final int position;
  final double scale;
  final Fighter moved;
  final bool best, original;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: best ? const Color(0xff1b2c34) : const Color(0xff111925),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: best ? const Color(0xff447865) : line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${ordinal(position)} position',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (original)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Text(
                      'Actuelle',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                  ),
                Text(
                  placementScore(entry.total),
                  key: ValueKey('position-score-$position'),
                  style: TextStyle(
                    color: best ? mint : null,
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Semantics(
              label:
                  'Base ${placementScore(entry.base)}, bonus personnels ${placementScore(entry.personal)}, zone ${placementScore(entry.area)}, bonus collectifs ${placementScore(entry.collective)}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  child: LayoutBuilder(
                    builder: (context, constraints) => ColoredBox(
                      color: line,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (value, color) in [
                            (entry.base, _baseColor),
                            (entry.personal, _personalColor),
                            (entry.area, _areaColor),
                            (entry.collective, _collectiveColor),
                          ])
                            SizedBox(
                              width: scale == 0
                                  ? 0
                                  : constraints.maxWidth *
                                        (value / scale).clamp(0.0, 1.0),
                              child: ColoredBox(color: color),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 7),
            ExcludeSemantics(
              child: Wrap(
                spacing: 14,
                runSpacing: 2,
                children: [
                  for (final (value, color) in [
                    (entry.base, _baseColor),
                    (entry.personal, _personalColor),
                    (entry.area, _areaColor),
                    (entry.collective, _collectiveColor),
                  ])
                    Text(
                      placementScore(value),
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 10,
              runSpacing: 2,
              children: [
                for (final f in entry.order)
                  Text(
                    f.name,
                    style: TextStyle(
                      fontSize: 11,
                      color: f.id == moved.id ? mint : muted,
                      fontWeight: f.id == moved.id
                          ? FontWeight.w800
                          : FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _NamePill extends StatelessWidget {
  const _NamePill(
    this.fighter, {
    required this.selected,
    this.prefix = '',
    this.itemName,
  });
  final Fighter fighter;
  final bool selected;
  final String prefix;
  final String? itemName;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: selected ? const Color(0xff1a3a34) : ink,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$prefix${fighter.name}',
          style: TextStyle(color: selected ? mint : muted, fontSize: 12),
        ),
        if (itemName != null) ...[
          const SizedBox(height: 3),
          EquippedItemLabel(itemName!),
        ],
      ],
    ),
  );
}

class _PanelTitle extends StatelessWidget {
  const _PanelTitle(this.label, this.icon);
  final String label;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 19, color: mint),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          label,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ),
    ],
  );
}

class _LegendItem extends StatelessWidget {
  const _LegendItem(this.color, this.label);
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 8, color: color),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(color: muted, fontSize: 11)),
    ],
  );
}

String ordinal(int index) => index == 0 ? '1re' : '${index + 1}e';

String _placementDifference(PlacementEstimate best, PlacementEstimate current) {
  final gain = best.total.round() - current.total.round();
  if (best.missedReserveHeals < current.missedReserveHeals) {
    return 'Plus d’alliés couverts par les soins de réserve';
  }
  if (gain > 0) {
    return '+${placementScore(gain)} dégâts estimés par rapport à l’ordre actuel';
  }
  if (best.reserveHealing - current.reserveHealing >
      PlacementEngine.scoreTolerance) {
    return 'Plus de PV rendus par les soins de réserve';
  }
  return PlacementEngine.compareEstimates(best, current) == 0
      ? 'Ordre actuel en tête'
      : 'Même total de dégâts affiché';
}

String placementScore(num value) {
  final digits = value.round().toString();
  return digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '\u202f',
  );
}
