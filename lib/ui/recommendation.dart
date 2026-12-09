import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/library.dart';
import '../domain/models.dart';
import '../domain/recommendation.dart';
import 'common.dart';
import 'opponent_attack.dart';
import 'placement.dart' show loadOwnedRecommendation, placementScore;
import 'teams.dart' show SynergySummary;

final _useEquipmentProvider = StateProvider<bool>((ref) => true);
final _threeTeamsProvider = StateProvider<bool>((ref) => false);
final _highPrecisionProvider = StateProvider<bool>((ref) => false);
final _fillEquipmentProvider = StateProvider<bool>((ref) => true);

typedef _RecommendationKey = ({
  String currentOrder,
  String? locationId,
  double? multiplier,
  bool withEquipment,
  bool fillEquipment,
  bool highPrecision,
  bool threeTeams,
});

final _calculationsProvider =
    Provider<Map<_RecommendationKey, Future<List<OwnedTeamRecommendation>>>>((
      ref,
    ) {
      ref.watch(libraryProvider);
      return {};
    });

typedef _RecommendationInput = (
  List<Fighter>,
  Raid,
  List<Synergy>,
  List<String>,
  double?,
  List<LoadoutBonus>,
  LoadoutBonus?,
  bool,
  bool,
  bool,
);

List<OwnedTeamRecommendation> _calculate(_RecommendationInput input) =>
    const OwnedTeamOptimizer().recommendTeams(
      input.$1,
      input.$2,
      input.$3,
      currentOrder: input.$4,
      referenceMultiplier: input.$5,
      items: input.$6,
      location: input.$7,
      fillEquipment: input.$8,
      highPrecision: input.$9,
      limit: input.$10 ? 3 : 1,
      includeAlternative: input.$10,
    );

Future<List<OwnedTeamRecommendation>> _calculateAfterFrame(
  _RecommendationInput input,
) async {
  await WidgetsBinding.instance.endOfFrame;
  if (kIsWeb) await Future<void>.delayed(Duration.zero);
  return compute(_calculate, input);
}

class OwnedTeamScreen extends ConsumerStatefulWidget {
  const OwnedTeamScreen({
    this.locationId,
    this.currentOrder = const [],
    super.key,
  });
  final String? locationId;
  final List<String> currentOrder;

  @override
  ConsumerState<OwnedTeamScreen> createState() => _OwnedTeamScreenState();
}

class _OwnedTeamScreenState extends ConsumerState<OwnedTeamScreen> {
  late String? _locationSelection = widget.locationId;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final referenceMultiplier = ref.watch(opponentAttackMultiplierProvider);
    final useEquipment = ref.watch(_useEquipmentProvider);
    final highPrecision = ref.watch(_highPrecisionProvider);
    final threeTeams = ref.watch(_threeTeamsProvider);
    final fillEquipment = useEquipment && ref.watch(_fillEquipmentProvider);
    final owned = library.cards.where((card) => card.owned).length;
    final locationId = library.location(_locationSelection)?.id;
    final ownedItems = useEquipment
        ? library.items.where((item) => item.owned).toList()
        : const <LoadoutBonus>[];
    Future<List<OwnedTeamRecommendation>>? calculation;
    if (owned >= 5) {
      final cache = ref.watch(_calculationsProvider);
      final key = (
        currentOrder: jsonEncode(widget.currentOrder),
        locationId: locationId,
        multiplier:
            referenceMultiplier ??
            (library.raid.enemyAttack == null
                ? OwnedTeamOptimizer.enemyAttackMultiplier
                : null),
        withEquipment: ownedItems.isNotEmpty,
        fillEquipment: ownedItems.isNotEmpty && fillEquipment,
        highPrecision: highPrecision,
        threeTeams: threeTeams,
      );
      // Move reused entries to the end so the oldest settings expire first.
      calculation = cache.remove(key);
      if (calculation == null) {
        late final Future<List<OwnedTeamRecommendation>> pending;
        pending =
            _calculateAfterFrame((
              library.cards,
              library.raid,
              library.synergies,
              widget.currentOrder,
              referenceMultiplier,
              ownedItems,
              library.location(locationId),
              fillEquipment,
              highPrecision,
              threeTeams,
            )).then(
              (result) {
                if (identical(cache[key], pending)) {
                  cache[key] = SynchronousFuture(result);
                }
                return result;
              },
              onError: (Object error, StackTrace stack) {
                if (identical(cache[key], pending)) cache.remove(key);
                Error.throwWithStackTrace(error, stack);
              },
            );
        calculation = pending;
      }
      cache[key] = calculation;
      if (cache.length > 8) cache.remove(cache.keys.first);
    }
    return FutureBuilder<List<OwnedTeamRecommendation>>(
      future: calculation,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final result = snapshot.data;
        return Column(
          children: [
            if (loading)
              Semantics(
                liveRegion: true,
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LinearProgressIndicator(),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
                      child: Text('Comparaison des équipes…'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: PageBody(
                children: [
                  Heading(
                    'Meilleure équipe théorique',
                    '$owned ${owned == 1 ? 'carte possédée' : 'cartes possédées'}',
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OpponentAttackButton(library.raid.enemyAttack),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: true,
                          label: Text('Avec équipement'),
                        ),
                        ButtonSegment(
                          value: false,
                          label: Text('Sans équipement'),
                        ),
                      ],
                      selected: {useEquipment},
                      showSelectedIcon: false,
                      onSelectionChanged: (values) =>
                          ref.read(_useEquipmentProvider.notifier).state =
                              values.single,
                    ),
                  ),
                  if (ownedItems.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: const Text('Remplir les emplacements d’objets'),
                        selected: fillEquipment,
                        onSelected: (value) =>
                            ref.read(_fillEquipmentProvider.notifier).state =
                                value,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: const Text('Recherche plus précise (plus lente)'),
                      selected: highPrecision,
                      onSelected: (value) =>
                          ref.read(_highPrecisionProvider.notifier).state =
                              value,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: const Text('Proposer les 3 meilleures équipes'),
                      selected: threeTeams,
                      onSelected: (value) =>
                          ref.read(_threeTeamsProvider.notifier).state = value,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (library.locations.isNotEmpty)
                    LoadoutChoice(
                      'Lieu de l’équipe',
                      'Aucun lieu',
                      locationId,
                      library.locations,
                      (value) => setState(() => _locationSelection = value),
                    ),
                  if (owned < 5)
                    Box(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Indique au moins cinq cartes possédées dans la collection.',
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () => context.go('/collection'),
                            icon: const Icon(Icons.style_outlined),
                            label: const Text('Ouvrir la collection'),
                          ),
                        ],
                      ),
                    )
                  else if (!loading)
                    if (result == null || result.isEmpty)
                      const Box(
                        child: Text(
                          'Impossible de calculer une recommandation.',
                        ),
                      )
                    else
                      for (final (index, team) in result.indexed) ...[
                        if (threeTeams)
                          Padding(
                            padding: const EdgeInsets.only(top: 16, bottom: 8),
                            child: Text(
                              index == 3
                                  ? 'Équipe alternative'
                                  : 'Équipe ${index + 1}',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        _RecommendationResult(
                          team,
                          library,
                          equipmentSlots: ownedItems
                              .fold<int>(0, (sum, item) => sum + item.quantity)
                              .clamp(0, 5),
                          referenceMultiplier: referenceMultiplier,
                          onOpen: () {
                            loadOwnedRecommendation(
                              ref,
                              team,
                              locationId: locationId,
                              itemIds: team.itemIds,
                            );
                            context.go('/');
                          },
                        ),
                      ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RecommendationResult extends StatelessWidget {
  const _RecommendationResult(
    this.result,
    this.library, {
    required this.onOpen,
    required this.equipmentSlots,
    required this.referenceMultiplier,
  });
  final OwnedTeamRecommendation result;
  final Library library;
  final VoidCallback onOpen;
  final int equipmentSlots;
  final double? referenceMultiplier;

  @override
  Widget build(BuildContext context) => Box(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${placementScore(result.placement.total)} dégâts estimés',
          key: const ValueKey('owned-score'),
          style: const TextStyle(
            color: mint,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          '${result.evaluated} ${equipmentSlots > 0 ? 'combinaisons évaluées' : 'ordres évalués'} · ${result.exhaustive ? 'Recherche exhaustive' : 'Recherche approximative'}',
          style: const TextStyle(color: muted),
        ),
        if (equipmentSlots > 0)
          Text(
            'Objets équipés ${result.itemIds.length}/$equipmentSlots',
            style: const TextStyle(color: muted),
          ),
        const SizedBox(height: 8),
        SynergySummary(result.placement.order, library.synergies),
        const Divider(height: 22),
        for (final (index, card) in result.placement.order.indexed) ...[
          _Position(
            index,
            card,
            result.attacks[card.id]!.attacks,
            result.attacks[card.id]!.openingShield,
            library.item(result.itemIds[card.id])?.name,
          ),
          if (index < result.placement.order.length - 1)
            const Divider(height: 18),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onOpen,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Tester dans la simulation'),
        ),
        const SizedBox(height: 8),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Hypothèses de survie'),
          children: [
            Text(
              'ATK ennemie de référence ${fmt(result.enemyAttack)}. '
              'Chaque attaque inflige ${pct(CombatRules.attackShare)} de l’ATK avant défense et capacités. '
              '${referenceMultiplier != null || library.raid.enemyAttack == null ? 'L’ATK ennemie est estimée à ${pct(referenceMultiplier ?? OwnedTeamOptimizer.enemyAttackMultiplier)} de l’ATK moyenne des cartes possédées. ' : ''}'
              'Si les PV d’une carte sont vides, ils sont estimés à son ATK. '
              'L’estimation compte les coups encaissés avant la défaite et chaque vie séparément. '
              'La zone dépend du nombre de cibles restantes. Les auras de réserve bonifient les attaques tant que leur porteur est vivant. '
              'Les esquives et les gels retardent les coups ennemis. L’estimation est plafonnée à 12 attaques. '
              'Les soins par tour des alliés et l’Accord des Potara peuvent agir depuis la réserve tant que leur porteur est vivant. '
              'La recherche garde les soigneurs de réserve derrière leurs alliés et leur attribue en priorité les objets de soutien dont ils peuvent activer les effets. '
              'Pour les cartes qui se transforment, le calcul suppose que 50 % des attaques ont lieu après transformation.',
              style: const TextStyle(color: muted, height: 1.45),
            ),
          ],
        ),
      ],
    ),
  );
}

class _Position extends StatelessWidget {
  const _Position(
    this.index,
    this.card,
    this.attacks,
    this.openingShield,
    this.itemName,
  );
  final int index;
  final Fighter card;
  final double attacks, openingShield;
  final String? itemName;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 22,
          child: Text(
            '${index + 1}',
            style: const TextStyle(color: muted, fontWeight: FontWeight.w700),
          ),
        ),
        FighterGlyph(card, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                card.name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if (itemName != null) ...[
                const SizedBox(height: 3),
                EquippedItemLabel(itemName!),
              ],
              Text(
                '${fmt(attacks)} attaques estimées'
                '${openingShield > 0 ? ' · Bouclier ${fmt(openingShield, 0)} PV' : ''}',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
