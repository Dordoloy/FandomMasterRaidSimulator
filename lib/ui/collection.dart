import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/library.dart';
import '../domain/models.dart';
import 'common.dart';
import 'ability_catalog.dart';
import 'loadout.dart';

class CollectionScreen extends StatelessWidget {
  const CollectionScreen({this.initialTab = 0, super.key});
  final int initialTab;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    initialIndex: initialTab,
    child: const Column(
      children: [
        TabBar(
          tabs: [
            Tab(text: 'Personnages'),
            Tab(text: 'Objets'),
            Tab(text: 'Lieux'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _CharactersTab(),
              LoadoutTab(locations: false),
              LoadoutTab(locations: true),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CharactersTab extends ConsumerStatefulWidget {
  const _CharactersTab();
  @override
  ConsumerState<_CharactersTab> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends ConsumerState<_CharactersTab> {
  String query = '', world = '', sort = 'name';
  Kind? kind;
  bool ownedOnly = false;

  Future<void> markOwned(Fighter card, bool owned) async {
    try {
      await ref.read(libraryProvider.notifier).setOwned(card.id, owned);
    } catch (_) {
      if (mounted) {
        toast(context, 'Impossible d’enregistrer le statut de la carte.');
      }
    }
  }

  Future<void> edit([Fighter? current]) async {
    final card = await editor<Fighter>(
      context,
      current == null ? 'Nouvelle carte' : 'Modifier la carte',
      FighterEditor(current, worlds: ref.read(libraryProvider).worlds),
    );
    if (card == null || !mounted) return;
    final library = ref.read(libraryProvider);
    await ref
        .read(libraryProvider.notifier)
        .save(
          library.copy(
            cards: [
              for (final f in library.cards)
                if (f.id == card.id) card else f,
              if (current == null) card,
            ],
          ),
        );
  }

  Future<void> menu(String action, Fighter fighter) async {
    if (action == 'edit') return edit(fighter);
    var library = ref.read(libraryProvider);
    if (action == 'duplicate') {
      await ref
          .read(libraryProvider.notifier)
          .save(
            library.copy(
              cards: [
                ...library.cards,
                fighter.withId(newId(), '${fighter.name} (copie)'),
              ],
            ),
          );
      return;
    }
    final affected = library.teams
        .where((t) => t.members.contains(fighter.id))
        .length;
    if (!await confirm(
      context,
      'Supprimer ${fighter.name} ?',
      affected == 0
          ? 'La carte sera retirée de la collection.'
          : 'La carte et les $affected composition(s) qui l’utilisent seront supprimées.',
    )) {
      return;
    }
    if (!mounted) return;
    library = ref.read(libraryProvider);
    await ref
        .read(libraryProvider.notifier)
        .save(
          library.copy(
            cards: library.cards.where((f) => f.id != fighter.id).toList(),
            teams: library.teams
                .where((t) => !t.members.contains(fighter.id))
                .toList(),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final ownedCount = library.cards.where((card) => card.owned).length;
    final worlds = library.worlds;
    final cards =
        library.cards
            .where(
              (f) =>
                  (!ownedOnly || f.owned) &&
                  '${f.name} ${f.world}'.toLowerCase().contains(
                    query.toLowerCase(),
                  ) &&
                  (world.isEmpty ||
                      !worlds.contains(world) ||
                      f.world.trim().toLowerCase() == world.toLowerCase()) &&
                  (kind == null ||
                      f.abilities.any(
                        (a) => a.effects.any((e) => e.kind == kind),
                      )),
            )
            .toList()
          ..sort(
            (a, b) => switch (sort) {
              'attack' => b.attack.compareTo(a.attack),
              'hp' => b.maxHp.compareTo(a.maxHp),
              'defense' => b.defense.compareTo(a.defense),
              'world' => a.world.compareTo(b.world),
              _ => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            },
          );
    return PageBody(
      children: [
        Heading(
          'Collection',
          '$ownedCount ${ownedCount == 1 ? 'carte possédée' : 'cartes possédées'} sur ${library.cards.length}',
          action: FilledButton.icon(
            onPressed: edit,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une carte'),
          ),
        ),
        Field(
          'Rechercher un nom ou un univers',
          value: query,
          onChanged: (v) => setState(() => query = v),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilterChip(
            label: const Text('Cartes possédées'),
            selected: ownedOnly,
            onSelected: (value) => setState(() => ownedOnly = value),
          ),
        ),
        const SizedBox(height: 8),
        ExpansionTile(
          title: const Text('Filtres et tri'),
          leading: const Icon(Icons.filter_list),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 12, bottom: 4),
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final filters = <Widget>[
                  Choice('Univers', world, {
                    '': 'Tous les univers',
                    for (final w in worlds) w: w,
                  }, (v) => setState(() => world = v ?? '')),
                  SearchableChoice(
                    'Capacité',
                    kind?.name ?? '',
                    {
                      '': 'Toutes les capacités',
                      for (final effect in Kind.values)
                        effect.name: effect.label,
                    },
                    (v) => setState(
                      () => kind = Kind.values
                          .where((e) => e.name == v)
                          .firstOrNull,
                    ),
                  ),
                  Choice('Trier par', sort, {
                    'name': 'Nom',
                    'world': 'Univers',
                    'attack': 'ATK',
                    'hp': 'PV max',
                    'defense': 'Défense',
                  }, (v) => setState(() => sort = v ?? 'name')),
                ];
                return box.maxWidth >= 780
                    ? Row(
                        children: [
                          for (var i = 0; i < filters.length; i++) ...[
                            if (i > 0) const SizedBox(width: 10),
                            Expanded(child: filters[i]),
                          ],
                        ],
                      )
                    : Column(children: filters);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (cards.isEmpty)
          const Box(
            child: Text('Aucune carte ne correspond à cette recherche.'),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final cols = box.maxWidth > 840
                ? 3
                : box.maxWidth > 540
                ? 2
                : 1;
            final width = (box.maxWidth - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final f in cards)
                  SizedBox(
                    width: width,
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => edit(f),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  FighterGlyph(f, size: 52),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          f.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 18,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          [
                                            f.world,
                                            if (f.rarity.isNotEmpty) f.rarity,
                                          ].join(' · '),
                                          style: const TextStyle(color: muted),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        FilterChip(
                                          key: ValueKey('owned-${f.id}'),
                                          label: const Text('Possédé'),
                                          avatar: Icon(
                                            f.owned
                                                ? Icons.check_box
                                                : Icons.check_box_outline_blank,
                                          ),
                                          showCheckmark: false,
                                          selected: f.owned,
                                          onSelected: (value) =>
                                              markOwned(f, value),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      ],
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    tooltip: 'Actions pour ${f.name}',
                                    onSelected: (v) => menu(v, f),
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Modifier'),
                                      ),
                                      PopupMenuItem(
                                        value: 'duplicate',
                                        child: Text('Dupliquer'),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Supprimer'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text(
                                '${fmt(f.attack)} ATK  ·  ${fmt(f.maxHp)} PV${f.hp == null ? ' estimés' : ''}',
                                style: const TextStyle(
                                  color: mint,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                f.role,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: muted),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final a in f.abilities.take(3))
                                    Tooltip(
                                      message: a.description,
                                      child: Chip(
                                        label: Text(a.name),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class FighterEditor extends StatefulWidget {
  const FighterEditor(this.fighter, {required this.worlds, super.key});
  final Fighter? fighter;
  final List<String> worlds;
  @override
  State<FighterEditor> createState() => _FighterEditorState();
}

class _FighterEditorState extends State<FighterEditor> {
  final form = GlobalKey<FormState>();
  late String name,
      attack,
      hp,
      rarity,
      art,
      engravingAbility,
      engravingAttack,
      engravingHp;
  late final TextEditingController world;
  final worldFocus = FocusNode();
  late bool owned;
  late final List<Ability> abilities;
  @override
  void initState() {
    super.initState();
    final f = widget.fighter;
    name = f?.name ?? '';
    world = TextEditingController(text: f?.world ?? '');
    attack = f?.attack.toString() ?? '';
    hp = f?.hp?.toString() ?? '';
    rarity = f?.rarity ?? '';
    art = f?.art ?? '';
    owned = f?.owned ?? false;
    engravingAbility = ((f?.engravingAbility ?? 0) * 100).toString();
    engravingAttack = (f?.engravingAttack ?? 0).toString();
    engravingHp = (f?.engravingHp ?? 0).toString();
    abilities = [...?f?.abilities];
  }

  @override
  void dispose() {
    world.dispose();
    worldFocus.dispose();
    super.dispose();
  }

  Future<void> image() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => art = base64Encode(bytes));
    } catch (_) {
      if (mounted) toast(context, 'Impossible d’ouvrir cette image.');
    }
  }

  Future<void> ability([int? index]) async {
    final edited = await editor<Ability>(
      context,
      'Capacité',
      abilityForm(index == null ? null : abilities[index]),
    );
    if (edited == null || !mounted) return;
    setState(() {
      if (index == null) {
        abilities.add(edited);
      } else {
        abilities[index] = edited;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: PageBody(
      children: [
        Field(
          'Nom',
          value: name,
          validation: Validation.text,
          onChanged: (v) => name = v,
        ),
        Autocomplete<String>(
          textEditingController: world,
          focusNode: worldFocus,
          optionsBuilder: (input) {
            final query = searchableText(input.text);
            if (query.isEmpty) return const <String>[];
            return widget.worlds.where(
              (name) =>
                  name != input.text && searchableText(name).startsWith(query),
            );
          },
          onSelected: (_) => worldFocus.unfocus(),
          fieldViewBuilder: (context, controller, focus, submit) => Field(
            'Univers',
            controller: controller,
            focusNode: focus,
            validation: Validation.text,
            onFieldSubmitted: (_) => submit(),
            suffixIcon: widget.worlds.isEmpty
                ? null
                : PopupMenuButton<String>(
                    tooltip: 'Choisir un univers existant',
                    position: PopupMenuPosition.under,
                    icon: const Icon(Icons.arrow_drop_down),
                    onOpened: focus.unfocus,
                    itemBuilder: (context) => [
                      for (final name in widget.worlds)
                        PopupMenuItem(value: name, child: Text(name)),
                    ],
                    onSelected: (name) {
                      controller.value = TextEditingValue(
                        text: name,
                        selection: TextSelection.collapsed(offset: name.length),
                      );
                    },
                  ),
          ),
        ),
        Field(
          'Rareté (facultatif)',
          value: rarity,
          onChanged: (v) => rarity = v,
        ),
        Field(
          'ATK',
          value: attack,
          validation: Validation.number,
          onChanged: (v) => attack = v,
        ),
        Field(
          'PV max',
          value: hp,
          validation: Validation.number,
          min: 1,
          hint: 'Égal à l’ATK par défaut',
          onChanged: (v) => hp = v,
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: image,
              icon: const Icon(Icons.image_outlined),
              label: Text(
                art.isEmpty ? 'Importer une image' : 'Remplacer l’image',
              ),
            ),
            if (art.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => art = ''),
                child: const Text('Retirer l’image'),
              ),
          ],
        ),
        SwitchListTile(
          title: const Text('Je possède cette carte'),
          contentPadding: EdgeInsets.zero,
          value: owned,
          onChanged: (value) => setState(() => owned = value),
        ),
        const Section('Gravure'),
        Field(
          'Bonus de capacité (%)',
          value: engravingAbility,
          validation: Validation.number,
          onChanged: (v) => engravingAbility = v,
        ),
        Field(
          'Bonus ATK (valeur fixe)',
          value: engravingAttack,
          validation: Validation.number,
          min: double.negativeInfinity,
          onChanged: (v) => engravingAttack = v,
        ),
        Field(
          'Bonus PV (valeur fixe)',
          value: engravingHp,
          validation: Validation.number,
          min: double.negativeInfinity,
          onChanged: (v) => engravingHp = v,
        ),
        const Section('Capacités'),
        for (var i = 0; i < abilities.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              title: Text(abilities[i].name),
              subtitle: Text(abilities[i].description),
              onTap: () => ability(i),
              trailing: IconButton(
                tooltip: 'Retirer la capacité',
                onPressed: () => setState(() => abilities.removeAt(i)),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: ability,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une capacité'),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            final enteredWorld = world.text.trim();
            final existingWorld = widget.worlds
                .where(
                  (name) => name.toLowerCase() == enteredWorld.toLowerCase(),
                )
                .firstOrNull;
            Navigator.pop(
              context,
              Fighter(
                widget.fighter?.id ?? newId(),
                name.trim(),
                existingWorld ?? enteredWorld,
                parseNumber(attack)!,
                hp: parseNumber(hp),
                defense: widget.fighter?.defense ?? 0,
                rarity: rarity.trim(),
                art: art,
                owned: owned,
                abilities: abilities,
                engravingAbility: parseNumber(engravingAbility)! / 100,
                engravingAttack: parseNumber(engravingAttack)!,
                engravingHp: parseNumber(engravingHp)!,
                averages: widget.fighter?.averages ?? const {},
                positions: widget.fighter?.positions ?? const {},
              ),
            );
          },
          child: const Text('Enregistrer la carte'),
        ),
      ],
    ),
  );
}

class AverageFields extends StatelessWidget {
  const AverageFields(this.fields, {super.key});
  final Map<String, double> fields;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Column(
      children: [
        for (final field in averageFields.entries)
          Field(
            field.value,
            value: fields[field.key]?.toString() ?? '',
            hint: 'Valeur héritée',
            validation: Validation.number,
            max: field.value.contains('0–1') ? 1 : double.infinity,
            onChanged: (v) {
              final n = parseNumber(v);
              if (n == null || !n.isFinite || n < 0) {
                fields.remove(field.key);
              } else {
                fields[field.key] = n;
              }
            },
          ),
      ],
    ),
  );
}
