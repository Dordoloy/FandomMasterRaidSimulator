import 'dart:convert';
import 'dart:io' show Directory, File, Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import '../domain/models.dart';
import 'initial.dart';
import 'web_snapshot_stub.dart'
    if (dart.library.js_interop) 'web_snapshot.dart'
    as web_snapshot;

class Observation {
  const Observation(
    this.name,
    this.members,
    this.attacks,
    this.enemies,
    this.damage,
    this.wave,
    this.won, {
    this.enemyCounts = const {},
  });
  final String name;
  final List<String> members;
  final List<double> attacks;
  final List<double?> enemies, damage;
  final int wave;
  final bool won;
  final Map<int, List<int>> enemyCounts;
  Json toJson() => {
    'name': name,
    'members': members,
    'attacks': attacks,
    'enemies': enemies,
    'damage': damage,
    'wave': wave,
    'won': won,
    'enemyCounts': enemyCounts.map((k, v) => MapEntry('$k', v)),
  };
  factory Observation.fromJson(Json j) {
    List<double?> optional(String key) =>
        List<num?>.from(j[key] ?? []).map((v) => v?.toDouble()).toList();
    return Observation(
      j['name'],
      List<String>.from(j['members']),
      List<num>.from(j['attacks']).map((v) => v.toDouble()).toList(),
      optional('enemies'),
      optional('damage'),
      integer(j, 'wave', 0),
      j['won'] == true,
      enemyCounts: (j['enemyCounts'] as Map? ?? const {}).map(
        (key, value) =>
            MapEntry(int.parse(key as String), List<int>.from(value as List)),
      ),
    );
  }
}

class Library {
  const Library({
    this.cards = initialCards,
    List<String> worlds = const [],
    this.teams = initialTeams,
    this.items = initialItems,
    this.locations = initialLocations,
    this.synergies = initialSynergies,
    this.raid = const Raid(),
    this.averages = const Averages(),
    this.profiles = const {},
    this.observations = const [],
  }) : _worlds = worlds;
  final List<Fighter> cards;
  final List<String> _worlds;
  final List<Team> teams;
  final List<LoadoutBonus> items, locations;
  final List<Synergy> synergies;
  final Raid raid;
  final Averages averages;
  final Map<String, Raid> profiles;
  final List<Observation> observations;

  List<String> get worlds {
    final names = <String, String>{};
    for (final name in [..._worlds, ...cards.map((card) => card.world)]) {
      final displayName = name.trim();
      if (displayName.isNotEmpty) {
        names.putIfAbsent(displayName.toLowerCase(), () => displayName);
      }
    }
    return names.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Library copy({
    List<Fighter>? cards,
    List<Team>? teams,
    List<LoadoutBonus>? items,
    List<LoadoutBonus>? locations,
    List<Synergy>? synergies,
    Raid? raid,
    Averages? averages,
    Map<String, Raid>? profiles,
    List<Observation>? observations,
  }) => Library(
    cards: cards ?? this.cards,
    worlds: worlds,
    teams: teams ?? this.teams,
    items: items ?? this.items,
    locations: locations ?? this.locations,
    synergies: synergies ?? this.synergies,
    raid: raid ?? this.raid,
    averages: averages ?? this.averages,
    profiles: profiles ?? this.profiles,
    observations: observations ?? this.observations,
  );

  /// Adds imported entries, replacing entries with the same stable identity.
  Library mergeImport(Library imported) {
    List<T> mergeBy<T, K>(
      List<T> current,
      List<T> incoming,
      K Function(T) key,
    ) {
      final entries = <K, T>{for (final entry in current) key(entry): entry};
      for (final entry in incoming) {
        entries[key(entry)] = entry;
      }
      return entries.values.toList();
    }

    final seenObservations = observations
        .map((o) => jsonEncode(o.toJson()))
        .toSet();
    return Library(
      cards: mergeBy(cards, imported.cards, (card) => card.id),
      worlds: [...worlds, ...imported.worlds],
      teams: mergeBy(teams, imported.teams, (team) => team.id),
      items: mergeBy(items, imported.items, (item) => item.id),
      locations: mergeBy(
        locations,
        imported.locations,
        (location) => location.id,
      ),
      synergies: mergeBy(
        synergies,
        imported.synergies,
        (synergy) => synergy.slots,
      ),
      raid: raid,
      averages: averages,
      profiles: {...profiles, ...imported.profiles},
      observations: [
        ...observations,
        for (final observation in imported.observations)
          if (seenObservations.add(jsonEncode(observation.toJson())))
            observation,
      ],
    );
  }

  List<Fighter> resolve(Team team) => [
    for (final id in team.members) ...cards.where((f) => f.id == id),
  ];
  LoadoutBonus? item(String? id) =>
      items.where((entry) => entry.id == id).firstOrNull;
  LoadoutBonus? location(String? id) =>
      locations.where((entry) => entry.id == id).firstOrNull;

  List<Fighter> combatLineup(
    List<Fighter> lineup, {
    String? locationId,
    Map<String, String> itemIds = const {},
  }) {
    final venue = location(locationId);
    final itemsById = {for (final entry in items) entry.id: entry};
    return lineup.map((fighter) {
      final equipped =
          itemsById[itemIds[fighter.id]]?.applyTo(fighter.withEngraving()) ??
          fighter.withEngraving();
      return venue?.applyTo(equipped) ?? equipped;
    }).toList();
  }

  List<Fighter> combatTeam(Team team) => combatLineup(
    resolve(team),
    locationId: team.locationId,
    itemIds: team.itemIds,
  );

  Json toJson() => {
    'version': 8,
    'cards': cards.map((f) => f.toJson()).toList(),
    'worlds': worlds,
    'teams': teams.map((t) => t.toJson()).toList(),
    'items': items.map((entry) => entry.toJson()).toList(),
    'locations': locations.map((entry) => entry.toJson()).toList(),
    'synergies': synergies.map((s) => s.toJson()).toList(),
    'raid': raid.toJson(),
    'averages': averages.toJson(),
    'profiles': profiles.map((k, v) => MapEntry(k, v.toJson())),
    'observations': observations.map((o) => o.toJson()).toList(),
  };
  String export() => const JsonEncoder.withIndent('  ').convert(toJson());
  factory Library.parse(String json) =>
      Library.fromJson(jsonDecode(json) as Json);

  factory Library.fromJson(Json j) {
    if (!const {1, 2, 3, 4, 5, 6, 7, 8}.contains(j['version']) ||
        j['cards'] is! List ||
        j['teams'] is! List) {
      throw const FormatException('Format de sauvegarde inconnu');
    }
    final version = integer(j, 'version', 8);
    Ability updatePotaraAura(Ability ability) {
      if (ability.requiresWorldAlly &&
          ability.trigger == Trigger.active &&
          ability.effects.any(
            (effect) =>
                effect.kind == Kind.attack && effect.target == Target.allies,
          )) {
        return Ability.fromJson({
          ...ability.toJson(),
          'trigger': Trigger.alive.name,
          'presence': Presence.team.name,
        });
      }
      return ability;
    }

    List<LoadoutBonus> readLoadout(String key, List<LoadoutBonus> defaults) {
      final saved = decodeList(j[key], (json) {
        var entry = LoadoutBonus.fromJson(json);
        if (key == 'items' &&
            entry.world.trim().isNotEmpty &&
            entry.worldAttack != .04) {
          entry = entry.copy(worldAttack: .04);
        }
        return version < 8 && key == 'items' && entry.id == 'potara'
            ? entry.copy(
                abilities: entry.abilities.map(updatePotaraAura).toList(),
              )
            : entry;
      });
      if (version >= 7) return saved;
      final ids = saved.map((entry) => entry.id).toSet();
      return [...saved, ...defaults.where((entry) => !ids.contains(entry.id))];
    }

    Raid readRaid(Json values) {
      if (version >= 4) return Raid.fromJson(values);
      // The original preset values meant “use the default” in older saves.
      return Raid.fromJson({
        ...values,
        if (values['enemyAttack'] == 850) 'enemyAttack': null,
        if (values['enemyHp'] == 4500) 'enemyHp': null,
      });
    }

    final legacyItems = <String, String>{
      if (version < 6)
        for (final card in j['cards'] as List)
          if (card is Map && card['id'] is String && card['itemId'] is String)
            card['id'] as String: card['itemId'] as String,
    };
    final l = Library(
      worlds: List<String>.from(j['worlds'] ?? const []),
      cards: decodeList(j['cards'], (card) {
        if (j['version'] != 1 || card['id'] != 'toshiro') {
          return Fighter.fromJson(card);
        }
        const previousArea = Ability('Attaque de zone', Trigger.before, [
          Effect(Kind.area, target: Target.others, value: .16),
        ]);
        final abilities = decodeList(card['abilities'], Ability.fromJson);
        final oldArea = jsonEncode(previousArea.toJson());
        return Fighter.fromJson({
          ...card,
          'abilities': [
            for (final ability in abilities)
              if (jsonEncode(ability.toJson()) == oldArea)
                initialCards
                    .firstWhere((fighter) => fighter.id == 'toshiro')
                    .abilities
                    .firstWhere(
                      (ability) => ability.effects.any(
                        (effect) => effect.kind == Kind.area,
                      ),
                    )
                    .toJson()
              else
                ability.toJson(),
          ],
        });
      }),
      teams: decodeList(j['teams'], (json) {
        final team = Team.fromJson(json);
        if (legacyItems.isEmpty) return team;
        return team.withItems({
          for (final id in team.members) id: ?legacyItems[id],
          ...team.itemIds,
        });
      }),
      items: readLoadout('items', initialItems),
      locations: readLoadout('locations', initialLocations),
      synergies: _sharedSynergies(
        decodeList(j['synergies'], Synergy.fromJson),
        addNewTiers: version < 3,
      ),
      raid: readRaid(j['raid']),
      averages: Averages.fromJson(j['averages']),
      profiles: (j['profiles'] as Map? ?? {}).map(
        (k, v) => MapEntry(k as String, readRaid(v)),
      ),
      observations: decodeList(j['observations'], Observation.fromJson),
    );
    final ids = l.cards.map((f) => f.id).toSet();
    final itemIds = l.items.map((entry) => entry.id).toSet();
    final locationIds = l.locations.map((entry) => entry.id).toSet();
    if (itemIds.length != l.items.length ||
        locationIds.length != l.locations.length ||
        [
          ...l.items,
          ...l.locations,
        ].any((entry) => entry.id.isEmpty || entry.name.trim().isEmpty) ||
        ids.length != l.cards.length ||
        l.teams.map((t) => t.id).toSet().length != l.teams.length ||
        l.cards.any(
          (f) =>
              f.id.isEmpty ||
              f.name.trim().isEmpty ||
              f.attack < 0 ||
              f.defense < 0 ||
              (f.hp != null && f.hp! <= 0),
        ) ||
        l.teams.any(
          (t) =>
              (t.locationId != null && !locationIds.contains(t.locationId)) ||
              t.members.length != 5 ||
              t.members.toSet().length != 5 ||
              !t.members.every(ids.contains) ||
              !t.locks.every(t.members.contains) ||
              !t.itemIds.keys.every(t.members.contains) ||
              !t.itemIds.values.every(itemIds.contains),
        ) ||
        [l.raid, ...l.profiles.values].any(
          (r) =>
              r.enemies < 1 ||
              r.enemies > 50 ||
              r.waves < 1 ||
              r.waves > 100 ||
              r.turns < 1 ||
              r.turns > 5000 ||
              (r.enemyHp != null && r.enemyHp! <= 0) ||
              (r.enemyAttack != null && r.enemyAttack! < 0) ||
              r.defense < 0 ||
              r.growth < 0,
        ) ||
        l.observations.any(
          (o) =>
              o.members.length != 5 ||
              o.attacks.length != 5 ||
              o.enemies.length != 5 ||
              o.damage.length != 5,
        )) {
      throw const FormatException('Cartes, équipes ou paramètres incohérents');
    }
    return l;
  }
}

List<Synergy> _sharedSynergies(
  List<Synergy> previous, {
  required bool addNewTiers,
}) {
  // Older saves had per-universe rules. Keep the original Bleach tier when
  // worlds disagree, and prefer an already-shared tier over any old rule.
  int priority(Synergy rule) => rule.appliesToAllWorlds
      ? 2
      : rule.world.toLowerCase() == 'bleach'
      ? 1
      : 0;
  final byTier = <int, Synergy>{};
  for (final rule in previous) {
    final existing = byTier[rule.slots];
    if (existing == null || priority(rule) > priority(existing)) {
      byTier[rule.slots] = rule;
    }
  }
  if (addNewTiers) {
    for (final rule in initialSynergies.take(2)) {
      byTier.putIfAbsent(rule.slots, () => rule);
    }
  }
  return [
    for (final tier in (byTier.keys.toList()..sort()))
      Synergy.allWorlds(
        tier,
        byTier[tier]!.attack,
        everyone: byTier[tier]!.everyone,
      ),
  ];
}

final libraryProvider = StateNotifierProvider<LibraryStore, Library>(
  (ref) => throw UnimplementedError(),
);

class LibraryStore extends StateNotifier<Library> {
  LibraryStore(SharedPreferences preferences)
    : this._(preferences, _load(preferences, const Library()));
  LibraryStore._(
    this.preferences,
    (Library, String) saved, [
    this._ownershipStore,
    this._snapshotFile,
  ]) : _committed = saved.$1,
       _revision = saved.$2,
       super(saved.$1);

  final SharedPreferences preferences;
  final SharedPreferencesAsync? _ownershipStore;
  final File? _snapshotFile;
  static const _key = 'raid-laboratory-v1';
  static const _ownedKey = 'raid-laboratory-owned-cards';
  Library _committed;
  String _revision;

  static (Library, String) _load(
    SharedPreferences store,
    Library initial, {
    String? ownership,
    String? snapshot,
  }) {
    final value = snapshot ?? store.getString(_key);
    final saved = value == null
        ? const <String, dynamic>{}
        : jsonDecode(value) as Json;
    final library = value == null ? initial : Library.fromJson(saved);
    final revision = saved['localRevision'] as String? ?? '';
    ownership ??= store.getString(_ownedKey);
    if (ownership != null) {
      try {
        final override = jsonDecode(ownership);
        if (override is Map &&
            override['revision'] == revision &&
            override['ids'] is List) {
          final ids = (override['ids'] as List).whereType<String>().toSet();
          final ownedItems = (override['itemIds'] as List?)
              ?.whereType<String>()
              .toSet();
          final quantities = override['itemQuantities'];
          return (
            library.copy(
              cards: [
                for (final card in library.cards)
                  card.owned == ids.contains(card.id)
                      ? card
                      : card.withOwnership(ids.contains(card.id)),
              ],
              items: ownedItems == null && quantities is! Map
                  ? null
                  : [
                      for (final item in library.items)
                        item.copy(
                          quantity:
                              quantities is Map &&
                                  quantities[item.id] is int &&
                                  quantities[item.id] >= 0
                              ? quantities[item.id] as int
                              : (ownedItems?.contains(item.id) == true ? 1 : 0),
                        ),
                    ],
            ),
            revision,
          );
        }
      } on FormatException {
        // A damaged ownership entry must not prevent loading the collection.
      }
    }
    return (library, revision);
  }

  static Future<LibraryStore> open(
    SharedPreferences preferences, {
    Directory? snapshotDirectory,
  }) async {
    // On Android, DataStore keeps the small ownership record separate from
    // the legacy preferences file that contains the full save and portraits.
    final ownershipStore = !kIsWeb && Platform.isAndroid
        ? SharedPreferencesAsync()
        : null;
    final ownership = await ownershipStore?.getString(_ownedKey);
    final directory =
        snapshotDirectory ??
        (!kIsWeb ? await getApplicationSupportDirectory() : null);
    final snapshotFile = directory == null
        ? null
        : File('${directory.path}/raid-laboratory-v1.json');
    final snapshot = kIsWeb
        ? await web_snapshot.readSnapshot()
        : snapshotFile != null && await snapshotFile.exists()
        ? await snapshotFile.readAsString()
        : null;
    if (snapshot != null || preferences.containsKey(_key)) {
      return LibraryStore._(
        preferences,
        _load(
          preferences,
          const Library(),
          ownership: ownership,
          snapshot: snapshot,
        ),
        ownershipStore,
        snapshotFile,
      );
    }

    final cards = await Future.wait(
      initialCards.map((card) async {
        final portrait = initialPortraits[card.id];
        if (portrait == null) return card;
        final bytes = await rootBundle.load('assets/portraits/$portrait');
        return card.withArt(
          base64Encode(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          ),
        );
      }),
    );
    final initial = const Library().copy(cards: cards);
    return LibraryStore._(
      preferences,
      _load(preferences, initial, ownership: ownership),
      ownershipStore,
      snapshotFile,
    );
  }

  Future<void> _pending = Future.value();
  Future<void> _write(Library library, Future<Library> Function() write) {
    state = library;
    return _pending = _pending.catchError((Object _) {}).then((_) async {
      try {
        _committed = await write();
      } catch (_) {
        // SharedPreferences updates its cache before the platform write.
        try {
          await preferences.reload();
        } catch (_) {
          // Keep the original write error if the platform is unavailable.
        }
        rethrow;
      } finally {
        if (mounted && identical(state, library)) state = _committed;
      }
    });
  }

  Future<void> save(Library library) {
    final revision = newId();
    final snapshot = jsonEncode({
      ...library.toJson(),
      'localRevision': revision,
    });
    return _write(library, () async {
      final file = _snapshotFile;
      if (kIsWeb) {
        await web_snapshot.writeSnapshot(snapshot);
      } else if (file != null) {
        await file.parent.create(recursive: true);
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(snapshot, flush: true);
        await temporary.rename(file.path);
      } else if (!await preferences.setString(_key, snapshot)) {
        throw StateError('Échec de l’enregistrement local');
      }
      _revision = revision;
      return library;
    });
  }

  Future<void> setOwned(String id, bool owned) => _saveOwnership(
    (library) => library.copy(
      cards: [
        for (final card in library.cards)
          if (card.id == id && card.owned != owned)
            card.withOwnership(owned)
          else
            card,
      ],
    ),
  );

  Future<void> setItemOwned(String id, bool owned) =>
      setItemQuantity(id, owned ? 1 : 0);

  Future<void> setItemQuantity(String id, int quantity) => _saveOwnership(
    (library) => library.copy(
      items: [
        for (final item in library.items)
          item.id == id
              ? item.copy(quantity: quantity < 0 ? 0 : quantity)
              : item,
      ],
    ),
  );

  Future<void> _saveOwnership(
    Library Function(Library) update,
  ) => _write(update(state), () async {
    final updated = update(_committed);
    // A full save supersedes its previous ownership list, even across restarts.
    final snapshot = jsonEncode({
      'revision': _revision,
      'ids': [
        for (final card in updated.cards)
          if (card.owned) card.id,
      ],
      'itemQuantities': {
        for (final item in updated.items)
          if (item.quantity > 0) item.id: item.quantity,
      },
      'itemIds': [
        for (final item in updated.items)
          if (item.owned) item.id,
      ],
    });
    final ownershipStore = _ownershipStore;
    if (ownershipStore != null) {
      await ownershipStore.setString(_ownedKey, snapshot);
    } else if (!await preferences.setString(_ownedKey, snapshot)) {
      throw StateError('Échec de l’enregistrement du statut');
    }
    return updated;
  });
}

String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);
