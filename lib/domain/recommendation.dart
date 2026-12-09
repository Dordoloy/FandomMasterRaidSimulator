import 'dart:math';

import 'models.dart';
import 'placement.dart';

class AttackEstimate {
  const AttackEstimate(
    this.attacks,
    this.withoutAbilities,
    this.openingShield, {
    this.thresholdUptimes = const {},
    this.reserveHealing = 0,
  });
  final double attacks, withoutAbilities, openingShield;
  final Map<Ability, double> thresholdUptimes;
  final double reserveHealing;
}

class OwnedTeamRecommendation {
  const OwnedTeamRecommendation(
    this.placement,
    this.attacks,
    this.enemyAttack,
    this.evaluated,
    this.exhaustive,
    this.itemIds,
  );

  final PlacementEstimate placement;
  final Map<String, AttackEstimate> attacks;
  final double enemyAttack;
  final int evaluated;
  final bool exhaustive;
  final Map<String, String> itemIds;
}

typedef _Assignment = ({List<Fighter> order, Map<String, String> itemIds});
typedef _Scored = ({
  PlacementEstimate placement,
  Map<String, AttackEstimate> attacks,
  Map<String, String> itemIds,
  int misplacedSupportItems,
});
typedef _Life = ({
  double health,
  double shield,
  double pressure,
  String activated,
  String revivalsUsed,
});
typedef _LifeForecast = ({
  double maxHealth,
  double health,
  double shield,
  double pressure,
  double recovery,
  double recurringShield,
  double hitRate,
  double firstHitRate,
  bool firstLife,
  String thresholdEffects,
  String watchedThresholds,
  String revivals,
});
typedef _ThresholdEffect = (
  Ability ability,
  double heal,
  double shield,
  double resist,
);
typedef _LifeResult = ({
  double turns,
  List<double> activeTurns,
  double healing,
});

class OwnedTeamOptimizer {
  const OwnedTeamOptimizer();

  static const maxAttacks = 12.0;
  static const transformationShare = .5;
  static const enemyAttackMultiplier = 1.25;
  static const _teamSize = 5;
  static const _placement = PlacementEngine();

  OwnedTeamRecommendation? recommend(
    List<Fighter> collection,
    Raid raid,
    List<Synergy> synergies, {
    List<String> currentOrder = const [],
    double? referenceMultiplier,
    List<LoadoutBonus> items = const [],
    LoadoutBonus? location,
    bool fillEquipment = false,
    bool highPrecision = false,
  }) => recommendTeams(
    collection,
    raid,
    synergies,
    currentOrder: currentOrder,
    referenceMultiplier: referenceMultiplier,
    items: items,
    location: location,
    fillEquipment: fillEquipment,
    highPrecision: highPrecision,
  ).firstOrNull;

  List<OwnedTeamRecommendation> recommendTeams(
    List<Fighter> collection,
    Raid raid,
    List<Synergy> synergies, {
    List<String> currentOrder = const [],
    double? referenceMultiplier,
    List<LoadoutBonus> items = const [],
    LoadoutBonus? location,
    bool fillEquipment = false,
    bool highPrecision = false,
    int limit = 1,
    bool includeAlternative = false,
    double? enemyAttackOverride,
  }) {
    if (limit <= 0) return [];
    final owned = collection
        .where((card) => card.owned)
        .map((card) => card.withEngraving())
        .toList();
    if (owned.length < _teamSize) return [];
    final ownedItems = items.where((item) => item.owned).toList();
    final itemCount = ownedItems.fold<int>(
      0,
      (sum, item) => sum + item.quantity,
    );
    final requiredItems = fillEquipment ? min(_teamSize, itemCount) : 0;
    Fighter atLocation(Fighter card) => location?.applyTo(card) ?? card;
    final variants = {
      for (final card in owned)
        card.id: {
          null: atLocation(card),
          for (final item in ownedItems)
            item.id: atLocation(item.applyTo(card)),
        },
    };
    final fighters = variants.values.expand((choices) => choices.values);
    final kits = _kits(fighters, raid);
    final lifeCache = <_LifeForecast, _LifeResult>{};
    // Keep the same opponent as different candidates are evaluated.
    final enemyAttack =
        enemyAttackOverride ??
        referenceEnemyAttack(owned, raid, multiplier: referenceMultiplier);
    final reserveHealers = enemyAttack > 0
        ? _placement.reserveHealers(owned, raid)
        : const <String>{};
    final supportItems = {
      if (reserveHealers.isNotEmpty)
        for (final item in ownedItems)
          if (item.abilities.isNotEmpty &&
              item.abilities.every(_supportsFromReserve))
            item.id: item.abilities,
    };
    Iterable<(String, String)> supportSwaps(_Assignment assignment) sync* {
      final (order: order, itemIds: itemIds) = assignment;
      for (final holder in order) {
        final abilities = supportItems[itemIds[holder.id]];
        if (abilities == null) continue;
        bool canUseFromReserve(Fighter card) =>
            reserveHealers.contains(card.id) &&
            abilities.every((ability) => ability.hasRequiredAlly(card, order));
        if (canUseFromReserve(holder)) continue;
        for (final healer in order) {
          if (!supportItems.containsKey(itemIds[healer.id]) &&
              canUseFromReserve(healer)) {
            yield (holder.id, healer.id);
          }
        }
      }
    }

    int compare(_Scored a, _Scored b) {
      if (a.placement.missedReserveHeals == b.placement.missedReserveHeals) {
        final equipment = a.misplacedSupportItems.compareTo(
          b.misplacedSupportItems,
        );
        if (equipment != 0) return equipment;
      }
      return PlacementEngine.compareEstimates(a.placement, b.placement);
    }

    final transformations = {
      for (final card in fighters.where(_placement.transforms)) card,
    };
    final exhaustiveBudget = highPrecision ? 80000 : 20000;
    // Count distinct assignments without treating identical copies as different.
    var counts = <int>[1, 0, 0, 0, 0, 0];
    int choose(int n, int k) {
      var result = 1;
      for (var i = 1; i <= k; i++) {
        result = result * (n - i + 1) ~/ i;
      }
      return result;
    }

    for (final item in ownedItems) {
      final next = List<int>.filled(_teamSize + 1, 0);
      for (var used = 0; used <= _teamSize; used++) {
        for (
          var copies = 0;
          copies <= min(item.quantity, _teamSize - used);
          copies++
        ) {
          next[used + copies] += counts[used] * choose(used + copies, copies);
        }
      }
      counts = next;
    }
    var assignments = 0;
    for (var used = requiredItems; used <= _teamSize; used++) {
      assignments += counts[used] * choose(_teamSize, used);
    }
    var permutations = 1;
    for (var i = 0; i < _teamSize; i++) {
      permutations *= owned.length - i;
    }
    final exhaustive =
        owned.length <= 8 && permutations * assignments <= exhaustiveBudget;
    var evaluated = 0;

    _Scored evaluate(_Assignment assignment) {
      final order = assignment.order;
      final transformed = {
        for (final card in order)
          if (transformations.contains(card)) card.id: transformationShare,
      };
      final attacks = _estimateAttacks(
        order,
        kits,
        raid,
        enemyAttack,
        transformed: transformed,
        synergies: synergies,
        lifeCache: lifeCache,
      );
      final placement = _placement.estimateOrder(
        order,
        attacks: attacks.map((id, estimate) => MapEntry(id, estimate.attacks)),
        transformed: transformed,
        synergies: synergies,
        thresholdUptimes: attacks.map(
          (id, value) => MapEntry(id, value.thresholdUptimes),
        ),
        reserveHealing: attacks.values.fold(
          0.0,
          (sum, e) => sum + e.reserveHealing,
        ),
        reserveHealers: reserveHealers,
        enemyHp: raid.enemyHp ?? max(1.0, enemyAttack),
        raid: raid,
      );
      if (order.length == _teamSize) evaluated++;
      return (
        placement: placement,
        attacks: attacks,
        itemIds: assignment.itemIds,
        misplacedSupportItems: supportSwaps(
          assignment,
        ).map((swap) => swap.$1).toSet().length,
      );
    }

    Iterable<_Assignment> equip(_Assignment assignment, String cardId) sync* {
      for (final MapEntry(key: itemId, value: card)
          in variants[cardId]!.entries) {
        if (itemId == null &&
            assignment.itemIds.length +
                    _teamSize -
                    assignment.order.length -
                    1 <
                requiredItems) {
          continue;
        }
        if (itemId != null &&
            assignment.itemIds.values.where((id) => id == itemId).length >=
                ownedItems.firstWhere((item) => item.id == itemId).quantity) {
          continue;
        }
        yield (
          order: [...assignment.order, card],
          itemIds: itemId == null
              ? assignment.itemIds
              : {...assignment.itemIds, cardId: itemId},
        );
      }
    }

    Iterable<_Assignment> extensions(_Assignment assignment) sync* {
      for (final card in owned) {
        if (!assignment.order.any((placed) => placed.id == card.id)) {
          yield* equip(assignment, card.id);
        }
      }
    }

    _Scored? best;
    bool isCurrentOrder(List<Fighter> order) =>
        order.length == currentOrder.length &&
        order.indexed.every((entry) => entry.$2.id == currentOrder[entry.$1]);

    int rank(_Scored a, _Scored b) {
      final comparison = compare(a, b);
      if (comparison != 0) return comparison;
      final aCurrent = isCurrentOrder(a.placement.order);
      final bCurrent = isCurrentOrder(b.placement.order);
      if (aCurrent != bCurrent) return aCurrent ? -1 : 1;
      return a.itemIds.length.compareTo(b.itemIds.length);
    }

    final bestTeams = <String, _Scored>{};
    void consider(_Scored scored) {
      final ids = scored.placement.order.map((card) => card.id).toList()
        ..sort();
      final key = ids.map((id) => '${id.length}:$id').join();
      final previousTeam = bestTeams[key];
      if (previousTeam == null || rank(scored, previousTeam) < 0) {
        bestTeams[key] = scored;
        if (!includeAlternative && bestTeams.length > limit) {
          final worst = bestTeams.entries.toList()
            ..sort((a, b) => rank(a.value, b.value));
          bestTeams.remove(worst.last.key);
        }
      }
      if (best == null || rank(scored, best!) < 0) best = scored;
    }

    final current = [for (final id in currentOrder) ?variants[id]?[null]];
    final currentIds = current.map((card) => card.id).toSet();
    final eligibleCurrent =
        currentOrder.length == _teamSize && currentIds.length == _teamSize;
    final scoredOrders = <String, _Scored>{};
    final considered = <String>{};
    String orderKey(List<Fighter> order) =>
        order.map((card) => card.id).join('|');
    void considerCandidate(_Assignment candidate, {bool shortlist = false}) {
      final order = candidate.order;
      if (eligibleCurrent &&
          candidate.itemIds.isEmpty &&
          order.every((card) => currentIds.contains(card.id))) {
        return;
      }
      final key = orderKey(order);
      if (!exhaustive &&
          !considered.add(
            '$key/${order.map((card) => candidate.itemIds[card.id] ?? '').join('|')}',
          )) {
        return;
      }
      final score = evaluate(candidate);
      consider(score);
      final previous = scoredOrders[key];
      if (shortlist && (previous == null || compare(score, previous) < 0)) {
        scoredOrders[key] = score;
      }
    }

    if (eligibleCurrent && requiredItems == 0) {
      for (final order in _placement.permutations(current)) {
        consider(evaluate((order: order, itemIds: const {})));
      }
    }

    const empty = (order: <Fighter>[], itemIds: <String, String>{});
    if (exhaustive) {
      void visit(_Assignment candidate) {
        if (candidate.order.length == _teamSize) {
          considerCandidate(candidate);
          return;
        }
        for (final next in extensions(candidate)) {
          visit(next);
        }
      }

      visit(empty);
    } else {
      var prefixes = <_Assignment>[empty];
      for (var size = 1; size < _teamSize; size++) {
        final scored = prefixes.expand(extensions).map(evaluate).toList()
          ..sort(compare);
        final byOrder = <String, int>{};
        prefixes = [];
        for (final candidate in scored) {
          final order = candidate.placement.order;
          if (ownedItems.isNotEmpty) {
            final key = orderKey(order);
            final count = byOrder.update(
              key,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
            if (count > (highPrecision ? 32 : 8)) continue;
          }
          prefixes.add((order: order, itemIds: candidate.itemIds));
          if (prefixes.length == (highPrecision ? 256 : 64)) break;
        }
      }
      for (final order in prefixes.expand(extensions)) {
        considerCandidate(
          order,
          shortlist: ownedItems.isNotEmpty && ownedItems.length <= 5,
        );
      }
      if (ownedItems.isNotEmpty && ownedItems.length <= 5) {
        void refineEquipment(List<Fighter> order) {
          final ids = order.map((card) => card.id).toList();
          void refine(_Assignment candidate) {
            if (candidate.order.length == _teamSize) {
              considerCandidate(candidate);
              return;
            }
            for (final next in equip(candidate, ids[candidate.order.length])) {
              refine(next);
            }
          }

          refine(empty);
        }

        final contenders = scoredOrders.values.toList()..sort(compare);
        final orders = {
          for (final contender in contenders.take(highPrecision ? 16 : 4))
            orderKey(contender.placement.order): contender.placement.order,
          if (eligibleCurrent) orderKey(current): current,
          orderKey(best!.placement.order): best!.placement.order,
        };
        for (final order in orders.values) {
          refineEquipment(order);
        }
        // With five equipped items, the winning composition has at most
        // 120 orders × 120 loadouts. Jointly vary both within that budget.
        if (120 * assignments <= exhaustiveBudget) {
          for (final order in _placement.permutations(best!.placement.order)) {
            refineEquipment(order);
          }
        } else {
          for (var pass = 0; pass < 3; pass++) {
            final previous = best!;
            for (final order in _placement.permutations(
              previous.placement.order,
            )) {
              considerCandidate((order: order, itemIds: previous.itemIds));
            }
            refineEquipment(best!.placement.order);
            if (identical(best!.placement, previous.placement)) break;
          }
        }
      }
      // Beam pruning can leave a useful swap unexplored with a large inventory.
      while (best!.misplacedSupportItems > 0) {
        final previous = best!;
        final order = previous.placement.order;
        for (final (holder, healer) in supportSwaps((
          order: order,
          itemIds: previous.itemIds,
        ))) {
          final itemIds = {
            ...previous.itemIds,
            healer: previous.itemIds[holder]!,
          }..remove(holder);
          final healerItem = previous.itemIds[healer];
          if (healerItem != null) itemIds[holder] = healerItem;
          considerCandidate((
            order: [
              for (final card in order) variants[card.id]![itemIds[card.id]]!,
            ],
            itemIds: itemIds,
          ));
        }
        if (identical(previous, best)) break;
      }
      // Check every order for the final composition and equipment, even when
      // the search pruned partial lineups or just changed an item assignment.
      final winner = best!;
      for (final order in _placement.permutations(winner.placement.order)) {
        considerCandidate((order: order, itemIds: winner.itemIds));
      }
    }
    final ranked = bestTeams.values.toList()..sort(rank);
    OwnedTeamRecommendation convert(_Scored scored) => OwnedTeamRecommendation(
      scored.placement,
      scored.attacks,
      enemyAttack,
      evaluated,
      exhaustive,
      scored.itemIds,
    );
    final results = ranked.take(limit).map(convert).toList();
    if (includeAlternative && ranked.length > limit) {
      final winnerIds = results.first.placement.order
          .map((card) => card.id)
          .toSet();
      int overlap(OwnedTeamRecommendation team) => team.placement.order
          .where((card) => winnerIds.contains(card.id))
          .length;
      String composition(OwnedTeamRecommendation team) {
        final ids = team.placement.order.map((card) => card.id).toList()
          ..sort();
        return ids.map((id) => '${id.length}:$id').join();
      }

      final used = results.map(composition).toSet();
      final candidates = ranked.skip(limit).map(convert).toList();
      final others = collection
          .where((card) => card.owned && !winnerIds.contains(card.id))
          .toList();
      if (others.length >= _teamSize) {
        candidates.addAll(
          recommendTeams(
            others,
            raid,
            synergies,
            currentOrder: currentOrder,
            referenceMultiplier: referenceMultiplier,
            items: items,
            location: location,
            fillEquipment: fillEquipment,
            highPrecision: highPrecision,
            limit: limit + 1,
            enemyAttackOverride: enemyAttack,
          ).where((team) => !used.contains(composition(team))),
        );
      }
      candidates.sort((a, b) {
        final difference = overlap(a).compareTo(overlap(b));
        return difference != 0
            ? difference
            : PlacementEngine.compareEstimates(a.placement, b.placement);
      });
      if (candidates.isNotEmpty) results.add(candidates.first);
    }
    return results;
  }

  static bool _supportsFromReserve(Ability ability) =>
      !ability.transformed &&
      ability.chance > 0 &&
      ability.effects.isNotEmpty &&
      ability.effects.every(
        (effect) =>
            effect.value > 0 &&
            effect.chance > 0 &&
            (ability.healsFromReserve(effect) ||
                (ability.trigger == Trigger.alive &&
                    ability.presence == Presence.team &&
                    effect.kind == Kind.attack &&
                    effect.target == Target.allies &&
                    effect.turns == 0)),
      );

  static const _survivalEffects = {
    Kind.dodge,
    Kind.resist,
    Kind.teamGuardAfterLoss,
    Kind.heal,
    Kind.lifeSteal,
    Kind.shield,
    Kind.freeze,
    Kind.stun,
    Kind.controlResist,
    Kind.revive,
    Kind.attackDown,
    Kind.burn,
  };
  static const _recurring = {
    Trigger.turn,
    Trigger.end,
    Trigger.before,
    Trigger.after,
    Trigger.hit,
  };

  Map<String, AttackEstimate> estimateAttacks(
    List<Fighter> order,
    Raid raid, {
    double? enemyAttack,
    List<Synergy> synergies = const [],
    Map<String, double>? transformed,
  }) => _estimateAttacks(
    order,
    _kits(order, raid),
    raid,
    enemyAttack ?? referenceEnemyAttack(order, raid),
    transformed:
        transformed ??
        {
          for (final card in order)
            if (_placement.transforms(card)) card.id: transformationShare,
        },
    synergies: synergies,
  );

  static double referenceEnemyAttack(
    Iterable<Fighter> cards,
    Raid raid, {
    double? multiplier,
  }) => raid
      .enemyStats(
        cards,
        attackMultiplier: multiplier ?? enemyAttackMultiplier,
        useConfiguredAttack: multiplier == null,
      )
      .attack;

  Map<Fighter, List<(Ability, Effect)>> _kits(
    Iterable<Fighter> cards,
    Raid raid,
  ) => {
    for (final card in cards)
      card: [
        for (final ability
            in card.withCopiedOpponentAbility(raid.abilities).abilities)
          for (final effect in ability.effects)
            if (_survivalEffects.contains(effect.kind)) (ability, effect),
      ],
  };

  Map<String, AttackEstimate> _estimateAttacks(
    List<Fighter> order,
    Map<Fighter, List<(Ability, Effect)>> kits,
    Raid raid,
    double enemyAttack, {
    required Map<String, double> transformed,
    required List<Synergy> synergies,
    Map<_LifeForecast, _LifeResult>? lifeCache,
  }) {
    final result = <String, AttackEstimate>{};
    final enemyHp = raid.enemyHp ?? max(1.0, enemyAttack);
    Map<String, double>? directDamage;
    Map<String, double>? usefulDamage;
    final enemyControls = [
      for (final ability in raid.abilities)
        if (_recurring.contains(ability.trigger))
          for (final effect in ability.effects)
            if (effect.kind.skipsTurn &&
                {Target.enemy, Target.enemies}.contains(effect.target))
              ((ability.chance * effect.chance).clamp(0.0, 1.0), effect.turns),
    ];
    double availableTurns(double susceptibility) {
      var rate = 1.0;
      for (final (chance, turns) in enemyControls) {
        rate *= pow(1 - chance * susceptibility, max(1, turns));
      }
      return rate;
    }

    final referenceTurns = availableTurns(1);
    final teamSynergies = activeSynergies(order, synergies);
    for (final (position, card) in order.indexed) {
      final living = order.sublist(position);
      bool hasInitiative(
        Iterable<Ability> abilities,
        Fighter owner,
        Iterable<Fighter> allies,
      ) => abilities.any(
        (ability) =>
            ability.trigger == Trigger.active &&
            !ability.transformed &&
            ability.chance == 1 &&
            ability.hasRequiredAlly(owner, allies) &&
            ability.effects.any(
              (effect) =>
                  effect.kind == Kind.initiative &&
                  effect.target == Target.self &&
                  effect.chance == 1,
            ),
      );
      final effectiveCard = card.withCopiedOpponentAbility(raid.abilities);
      final allyInitiative = hasInitiative(
        effectiveCard.abilities,
        card,
        living,
      );
      final enemy = Fighter(
        'enemy',
        'Adversaire',
        'Raid',
        enemyAttack,
        abilities: raid.abilities,
      );
      final enemyInitiative = hasInitiative(raid.abilities, enemy, [enemy]);
      final enemyFirst = allyInitiative == enemyInitiative
          ? raid.enemyFirst
          : enemyInitiative;
      final passiveAttack = <Fighter, double>{};
      double healingPower(Fighter fighter) => passiveAttack.putIfAbsent(
        fighter,
        () =>
            _placement.passiveAttackPower(fighter, living, teamSynergies, raid),
      );
      final hp = card.maxHp;
      final incoming = CombatRules.hitDamage(
        enemyAttack,
        defense: card.defense,
      );
      var pressure = incoming, recovery = 0.0, reserveRecovery = 0.0;
      var openingShield = 0.0, recurringShield = 0.0;
      var dodgeHitRate = 1.0, freezeHitRate = 1.0, openingFreezeHitRate = 1.0;
      var targetedFreezeHitRate = 1.0;
      var enemyAttackFactor = 1.0;
      var controlSusceptibility = 1.0;
      final revivals = <(double health, double chance, int uses)>[];
      final thresholdEffects = <_ThresholdEffect>[];
      final watchedThresholds = card.abilities
          .where(
            (ability) =>
                (ability.trigger == Trigger.evolution ||
                    ability.trigger == Trigger.lowHealth) &&
                ability.effects.any((effect) => effect.kind == Kind.attack) &&
                ability.hasRequiredAlly(card, living),
          )
          .toList();
      final baseHitCount = incoming <= 0
          ? maxAttacks
          : max(1.0, (hp / incoming - 1e-9).ceilToDouble());
      final baseTurns = baseHitCount.clamp(1.0, maxAttacks);
      final enemyKit = enemy.withCopiedOpponentAbility(card.abilities);
      final enemySilence = CombatRules.silenceCoverage(
        effectiveCard.abilities,
        baseTurns,
        targetActsFirst: enemyFirst,
      );
      final enemyCriticals = <CriticalRoll>[];
      final enemyMultihits = <StrikePattern>[];
      var enemyAttackBonus = 0.0;
      for (final ability in enemyKit.abilities) {
        for (final effect in ability.effects) {
          final chance = (ability.chance * effect.chance * (1 - enemySilence))
              .clamp(0.0, 1.0);
          if (effect.target != Target.self) continue;
          if (effect.kind == Kind.critical &&
              {
                Trigger.before,
                Trigger.active,
                Trigger.alive,
              }.contains(ability.trigger)) {
            enemyCriticals.add((
              multiplier: max(1.0, effect.value),
              chance: chance,
            ));
          } else if (effect.kind == Kind.multiHit &&
              ability.trigger == Trigger.before) {
            enemyMultihits.add((
              strikes: effect.stacks,
              strength: effect.value,
              chance: chance,
            ));
          } else if (effect.kind == Kind.attack &&
              {Trigger.active, Trigger.alive}.contains(ability.trigger)) {
            enemyAttackBonus += effect.value * chance;
          }
        }
      }
      if (incoming > 0) {
        pressure *=
            CombatRules.expectedActionDamage(
              enemyAttack * max(0, 1 + enemyAttackBonus),
              card.defense,
              CombatRules.strikePatterns(enemyMultihits),
              enemyCriticals,
            ) /
            incoming;
      }
      for (final ability in enemyKit.abilities) {
        if (!{Trigger.active, Trigger.alive}.contains(ability.trigger)) {
          continue;
        }
        for (final effect in ability.effects) {
          if (effect.kind != Kind.reflect || effect.target != Target.self) {
            continue;
          }
          final dealt = (directDamage ??= _placement.damagePerAction(
            order,
            transformed: transformed,
            synergies: synergies,
            raid: raid,
          ))[card.id]!;
          pressure +=
              dealt *
              effect.value.clamp(0.0, 1.0) *
              ability.chance *
              effect.chance *
              (1 - enemySilence);
        }
      }
      for (final (sourcePosition, source) in order.indexed) {
        for (final (ability, effect) in kits[source]!) {
          if (!ability.hasRequiredAlly(source, living)) continue;
          final probability = (ability.chance * effect.chance).clamp(0.0, 1.0);
          final transformation = (transformed[source.id] ?? 0).clamp(0.0, 1.0);
          final uptime = ability.transformed ? transformation : 1.0;
          if (effect.kind == Kind.teamGuardAfterLoss) {
            if (position > 0 &&
                sourcePosition >= position &&
                effect.target == Target.allies) {
              pressure *=
                  1 - effect.value.clamp(0.0, 1.0) * probability * uptime;
            }
            continue;
          }
          if (effect.kind.skipsTurn) {
            if (source == card &&
                _recurring.contains(ability.trigger) &&
                {Target.enemy, Target.enemies}.contains(effect.target)) {
              final proc = CombatRules.actionProcs(
                card.abilities,
                ability.trigger,
                probability,
                transformedShare: transformation,
              );
              final unfrozen = pow(
                1 - proc.chance * uptime,
                max(1, effect.turns),
              ).toDouble();
              if (effect.target == Target.enemy) {
                targetedFreezeHitRate *= unfrozen;
              } else {
                freezeHitRate *= unfrozen;
              }
              if (ability.trigger == Trigger.turn) {
                openingFreezeHitRate *= unfrozen;
              }
            }
            continue;
          }
          if (effect.kind == Kind.attackDown || effect.kind == Kind.burn) {
            final reserveAttackDebuff =
                sourcePosition > position &&
                raid.reserveSupport &&
                ability.presence == Presence.team &&
                ability.trigger == Trigger.alive &&
                effect.kind == Kind.attackDown;
            if ((source == card || reserveAttackDebuff) &&
                ability.trigger != Trigger.death &&
                effect.attackPenalty > 0 &&
                {Target.enemy, Target.enemies}.contains(effect.target)) {
              final turns = baseTurns;
              final repeats =
                  _recurring.contains(ability.trigger) ||
                  ability.trigger == Trigger.alive ||
                  ability.trigger == Trigger.active;
              final opportunities = repeats ? turns : 1.0;
              final proc = CombatRules.actionProcs(
                source.abilities,
                ability.trigger,
                probability,
                transformedShare: transformation,
              );
              final activations = ability.limit > 0
                  ? min(opportunities * proc.chance, ability.limit.toDouble())
                  : opportunities * proc.chance;
              final duration = effect.turns == 0 ? turns : effect.turns;
              final coverage = ability.limit == 0 && repeats
                  ? 1 - pow(1 - proc.chance, min(turns, duration))
                  : (activations * duration / turns).clamp(0.0, 1.0);
              enemyAttackFactor *= 1 - effect.attackPenalty * uptime * coverage;
            }
            continue;
          }
          final eligible = switch (effect.target) {
            Target.self => source == card,
            Target.allies || Target.injured || Target.ally =>
              (effect.target != Target.ally ||
                      (source != card &&
                          (ability.trigger != Trigger.combat ||
                              order.firstWhere((ally) => ally != source) ==
                                  card))) &&
                  (source == card ||
                      ((ability.presence == Presence.team ||
                              ability.healsFromReserve(effect)) &&
                          (ability.trigger == Trigger.combat ||
                              (raid.reserveSupport &&
                                  ability.trigger != Trigger.entry &&
                                  ability.trigger != Trigger.active &&
                                  sourcePosition >= position)))),
            _ => false,
          };
          if (!eligible) continue;
          if (effect.kind == Kind.lifeSteal) {
            if (source == card &&
                {Trigger.active, Trigger.alive}.contains(ability.trigger)) {
              final dealt = (usefulDamage ??= _placement.damagePerAction(
                order,
                transformed: transformed,
                synergies: synergies,
                raid: raid,
                enemyHp: enemyHp,
              ))[card.id]!;
              recovery +=
                  dealt * effect.value.clamp(0.0, 1.0) * probability * uptime;
            }
            continue;
          }
          final magnitude = max(
            0.0,
            effect.value *
                switch (effect.basis) {
                  Basis.fixed => 1,
                  Basis.health => hp,
                  Basis.sourceHealth => source.maxHp,
                  Basis.attack =>
                    effect.kind == Kind.heal
                        ? healingPower(source)
                        : source.attack,
                  Basis.targetAttack =>
                    effect.kind == Kind.heal ? healingPower(card) : card.attack,
                },
          );
          switch (effect.kind) {
            case Kind.controlResist:
              controlSusceptibility *=
                  1 - effect.value.clamp(0.0, 1.0) * probability * uptime;
            case Kind.dodge || Kind.resist:
              if (ability.trigger == Trigger.death ||
                  ability.trigger == Trigger.kill) {
                continue;
              }
              if (effect.kind == Kind.resist &&
                  ability.trigger.atHealthThreshold) {
                thresholdEffects.add((
                  ability,
                  0,
                  0,
                  effect.value * probability,
                ));
                continue;
              }
              final duration =
                  effect.turns > 0 && !_recurring.contains(ability.trigger)
                  ? min(1.0, effect.turns / baseTurns)
                  : 1.0;
              final coverage = probability * uptime * duration;
              if (effect.kind == Kind.dodge) {
                dodgeHitRate *= 1 - coverage;
              } else {
                pressure *= 1 - effect.value.clamp(0.0, 1.0) * coverage;
              }
            case Kind.revive
                when ability.trigger == Trigger.death && source == card:
              final uses = ability.limit > 0 ? ability.limit : 1;
              final health = hp * effect.value.clamp(0.0, 1.0);
              if (health > 0 && probability > 0) {
                revivals.add((health, probability, uses));
              }
            case Kind.heal || Kind.shield:
              final shield = effect.kind == Kind.shield;
              final amount = magnitude * probability;
              if (ability.trigger.atHealthThreshold) {
                thresholdEffects.add((
                  ability,
                  shield ? 0.0 : amount,
                  shield ? amount : 0.0,
                  0,
                ));
                continue;
              }
              if (_recurring.contains(ability.trigger) ||
                  ability.trigger == Trigger.active ||
                  ability.trigger == Trigger.alive) {
                final share = ability.limit == 0
                    ? 1.0
                    : min(1.0, ability.limit / baseTurns);
                final perTurn = amount * uptime * share;
                if (shield) {
                  recurringShield += perTurn;
                } else {
                  recovery += perTurn;
                  if (sourcePosition > position) reserveRecovery += perTurn;
                }
              } else if (shield &&
                  {Trigger.combat, Trigger.entry}.contains(ability.trigger)) {
                openingShield += amount;
              }
            default:
              break;
          }
        }
      }
      if (incoming > 0 && enemyAttackFactor < 1) {
        pressure *=
            CombatRules.hitDamage(
              enemyAttack * enemyAttackFactor,
              defense: card.defense,
            ) /
            incoming;
      }
      if (targetedFreezeHitRate < 1) {
        final perAction = (directDamage ??= _placement.damagePerAction(
          order,
          transformed: transformed,
          synergies: synergies,
          raid: raid,
        ))[card.id]!;
        // A replacement opponent can retaliate when the controlled target
        // falls. Estimate the replacement rate from damage and enemy HP.
        final replacement = (perAction / enemyHp).clamp(0.0, 1.0);
        freezeHitRate *=
            targetedFreezeHitRate + (1 - targetedFreezeHitRate) * replacement;
      }
      final hitRate = dodgeHitRate * freezeHitRate;
      final openingHit = enemyFirst
          ? dodgeHitRate * openingFreezeHitRate
          : hitRate;
      for (final ability in watchedThresholds) {
        if (ability.trigger == Trigger.evolution &&
            !thresholdEffects.any((effect) => effect.$1 == ability)) {
          thresholdEffects.add((ability, 0, 0, 0));
        }
      }
      final useTurnProbabilities =
          (recovery > 0 && hitRate > 0 && hitRate < 1) ||
          watchedThresholds.isNotEmpty;

      _LifeResult expectedLife(
        double health, {
        double shield = 0,
        bool firstLife = false,
      }) {
        final firstHitRate = firstLife ? openingHit : hitRate;
        final events = firstLife
            ? thresholdEffects
            : const <_ThresholdEffect>[];
        final eventIndexes = [
          for (final ability in watchedThresholds)
            events.indexWhere((event) => event.$1 == ability),
        ];
        final key = (
          maxHealth: hp,
          health: health,
          shield: shield,
          pressure: pressure,
          recovery: recovery,
          recurringShield: recurringShield,
          hitRate: hitRate,
          firstHitRate: firstHitRate,
          firstLife: firstLife,
          thresholdEffects: events
              .map(
                (event) => (event.$1.threshold, event.$2, event.$3, event.$4),
              )
              .join('|'),
          watchedThresholds: [
            for (final (i, ability) in watchedThresholds.indexed)
              (ability.trigger, ability.threshold, eventIndexes[i]),
          ].join('|'),
          revivals: watchedThresholds.isEmpty ? '' : revivals.toString(),
        );
        final cached = lifeCache?[key];
        if (cached != null) return cached;

        // Split each turn into a hit and a miss. A missed hit gives the
        // healer another turn, which can change whether the next hit is lethal.
        double roundState(double value) =>
            value.abs() < 1e9 ? (value * 1e6).roundToDouble() / 1e6 : value;
        var survivors = <_Life, double>{
          (
            health: health,
            shield: shield,
            pressure: pressure,
            activated: '0' * events.length,
            revivalsUsed: '0' * revivals.length,
          ): 1,
        };
        var expected = 0.0, healing = 0.0;
        final activeTurns = List<double>.filled(watchedThresholds.length, 0);
        void recordAttack(double health, String activated, double mass) {
          for (final (i, ability) in watchedThresholds.indexed) {
            final event = eventIndexes[i];
            final enabled = ability.trigger == Trigger.lowHealth
                ? health < hp * ability.threshold
                : event >= 0 && activated[event] == '1';
            if (enabled) activeTurns[i] += mass;
          }
        }

        for (var turn = 0; turn < 64 && survivors.isNotEmpty; turn++) {
          final next = <_Life, double>{};
          final chance = turn == 0 ? firstHitRate : hitRate;
          void retain(_Life state, double mass) {
            if (mass < 1e-10) return;
            if (enemyFirst) {
              recordAttack(state.health, state.activated, mass);
            }
            next.update(
              state,
              (existing) => existing + mass,
              ifAbsent: () => mass,
            );
          }

          for (final entry in survivors.entries) {
            final state = entry.key;
            final mass = entry.value;
            expected += mass;
            final healed = turn == 0 && firstLife
                ? state.health
                : min(hp, state.health + recovery);
            healing += (healed - state.health) * mass;
            if (!enemyFirst) recordAttack(healed, state.activated, mass);
            retain((
              health: roundState(healed),
              shield: state.shield,
              pressure: state.pressure,
              activated: state.activated,
              revivalsUsed: state.revivalsUsed,
            ), mass * (1 - chance));
            final incoming = max(0.0, state.pressure - recurringShield);
            final absorbed = min(state.shield, incoming);
            var remaining = healed - (incoming - absorbed);
            if (remaining <= 1e-9) {
              if (watchedThresholds.isNotEmpty) {
                var revivalMass = mass * chance;
                for (final (index, (health, probability, uses))
                    in revivals.indexed) {
                  final used = state.revivalsUsed.codeUnitAt(index) - 48;
                  if (used >= uses) continue;
                  retain((
                    health: health,
                    shield: 0,
                    pressure: state.pressure,
                    activated: state.activated,
                    revivalsUsed: state.revivalsUsed.replaceRange(
                      index,
                      index + 1,
                      String.fromCharCode(49 + used),
                    ),
                  ), revivalMass * probability);
                  revivalMass *= 1 - probability;
                }
              }
              continue;
            }
            var shieldLeft = state.shield - absorbed;
            var nextPressure = state.pressure;
            var activated = state.activated;
            final beforeEffects = remaining;
            for (final (i, (ability, heal, bonus, resist)) in events.indexed) {
              if (activated[i] != '0' ||
                  beforeEffects >= hp * ability.threshold) {
                continue;
              }
              activated = activated.replaceRange(i, i + 1, '1');
              remaining = min(hp, remaining + heal);
              shieldLeft += bonus;
              nextPressure *= 1 - resist.clamp(0.0, 1.0);
            }
            retain((
              health: roundState(remaining),
              shield: roundState(shieldLeft),
              pressure: nextPressure,
              activated: activated,
              revivalsUsed: state.revivalsUsed,
            ), mass * chance);
          }
          if (firstLife && expected >= maxAttacks + 1) break;
          survivors = next;
        }
        final result = (
          turns: expected,
          activeTurns: activeTurns,
          healing: healing,
        );
        lifeCache?[key] = result;
        return result;
      }

      ({double hits, double healing}) hitsToFall(
        double health, {
        double shield = 0,
        bool firstLife = false,
      }) {
        final triggered = <int>{};
        var damagePerHit = pressure;
        var healing = 0.0;
        for (var hits = 1; hits <= maxAttacks + 1; hits++) {
          if (hits > 1 || !firstLife) {
            final healed = min(hp, health + recovery / hitRate);
            healing += healed - health;
            health = healed;
          }
          final regenerated = hits == 1
              ? recurringShield
              : recurringShield / hitRate;
          final absorbed = min(shield, max(0.0, damagePerHit - regenerated));
          shield -= absorbed;
          health -= max(0.0, damagePerHit - regenerated - absorbed);
          if (health <= 1e-9) return (hits: hits.toDouble(), healing: healing);
          if (firstLife) {
            final healthBeforeEffects = health;
            for (final (i, (ability, heal, bonus, resist))
                in thresholdEffects.indexed) {
              if (healthBeforeEffects < hp * ability.threshold &&
                  triggered.add(i)) {
                health = min(hp, health + heal);
                shield += bonus;
                damagePerHit *= 1 - resist.clamp(0.0, 1.0);
              }
            }
          }
        }
        return (hits: maxAttacks + 1, healing: healing);
      }

      var attacks = maxAttacks;
      var attackTurns = maxAttacks;
      var healingReceived = 0.0;
      final activeThresholdTurns = List<double>.filled(
        watchedThresholds.length,
        0,
      );
      if (hitRate > 0 && pressure > 0) {
        double life(
          double health, {
          double shield = 0,
          bool firstLife = false,
          double weight = 1,
        }) {
          if (!useTurnProbabilities) {
            final forecast = hitsToFall(
              health,
              shield: shield,
              firstLife: firstLife,
            );
            healingReceived += forecast.healing * weight;
            return forecast.hits / hitRate * weight;
          }
          final forecast = expectedLife(
            health,
            shield: shield,
            firstLife: firstLife,
          );
          healingReceived += forecast.healing * weight;
          for (var i = 0; i < activeThresholdTurns.length; i++) {
            activeThresholdTurns[i] += forecast.activeTurns[i] * weight;
          }
          return forecast.turns * weight;
        }

        var turns = life(hp, shield: openingShield, firstLife: true);
        if (watchedThresholds.isEmpty) {
          for (final (health, chance, uses) in revivals) {
            final expectedUses = chance == 1
                ? uses.toDouble()
                : chance * (1 - pow(chance, uses)) / (1 - chance);
            turns += life(health, weight: expectedUses);
          }
        }
        final opening = enemyFirst
            ? (useTurnProbabilities ? 1 : openingHit / hitRate)
            : 0;
        attackTurns = max(0, turns - opening);
        attacks = attackTurns.clamp(0.0, maxAttacks);
      }
      final baseline =
          (baseHitCount - (raid.enemyFirst && incoming > 0 ? 1 : 0)).clamp(
            0.0,
            maxAttacks,
          );
      result[card.id] = AttackEstimate(
        attacks * availableTurns(controlSusceptibility),
        baseline * referenceTurns,
        openingShield,
        reserveHealing: recovery > 0
            ? healingReceived * reserveRecovery / recovery
            : 0,
        thresholdUptimes: {
          for (final (i, ability) in watchedThresholds.indexed)
            ability: attackTurns == 0
                ? 0
                : (activeThresholdTurns[i] / attackTurns).clamp(0.0, 1.0),
        },
      );
    }
    return result;
  }
}
