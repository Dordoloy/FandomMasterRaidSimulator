import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/library.dart';
import '../domain/models.dart';
import 'common.dart';
import 'ability_catalog.dart';
import 'loadout.dart';
import 'portrait_crop.dart';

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
                : box.maxWidth >= 300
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
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  FighterGlyph(f, size: 40),
                                  PopupMenuButton<String>(
                                    tooltip: 'Actions pour ${f.name}',
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 40,
                                      minHeight: 40,
                                    ),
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
                              const SizedBox(height: 6),
                              Text(
                                f.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                [
                                  f.world,
                                  if (f.rarity.isNotEmpty) f.rarity,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight:
                                      MediaQuery.textScalerOf(
                                            context,
                                          ).scale(16) *
                                          3 +
                                      4,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${fmt(f.withEvolution().attack)} ATK · ${fmt(f.withEvolution().maxHp)} PV${f.hp == null ? ' estimés' : ''}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: mint,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      f.role.isEmpty ? '\u200b' : f.role,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              FilterChip(
                                key: ValueKey('owned-${f.id}'),
                                label: const Text('Possédé'),
                                avatar: Icon(
                                  f.owned
                                      ? Icons.check_box
                                      : Icons.check_box_outline_blank,
                                  size: 18,
                                ),
                                showCheckmark: false,
                                selected: f.owned,
                                onSelected: (value) => markOwned(f, value),
                                visualDensity: VisualDensity.compact,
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
  late String name, attack, hp, rarity, art;
  late final TextEditingController world;
  final worldFocus = FocusNode();
  late bool owned;
  late EvolutionStage evolution;
  late EngravingType engravingType;
  late String engravingGrade;
  late bool keepLegacyEngraving;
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
    evolution = f?.evolution ?? EvolutionStage.none;
    engravingType = f?.engravingType ?? EngravingType.none;
    engravingGrade = engravingGrades.containsKey(f?.engravingGrade)
        ? f!.engravingGrade!
        : 'F-';
    keepLegacyEngraving =
        f != null &&
        (f.engravingAbility != 0 ||
            f.engravingAttack != 0 ||
            f.engravingHp != 0);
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
      if (!mounted) return;
      final cropped = await cropPortrait(context, bytes);
      if (mounted && cropped != null) {
        setState(() => art = base64Encode(cropped));
      }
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
        const Section('Évolution'),
        DropdownButtonFormField<EvolutionStage>(
          isExpanded: true,
          initialValue: evolution,
          decoration: const InputDecoration(labelText: 'Stade d’évolution'),
          items: [
            for (final stage in EvolutionStage.values)
              DropdownMenuItem(
                value: stage,
                child: Text(
                  stage == EvolutionStage.none
                      ? stage.label
                      : '${stage.label} · +${(stage.bonus * 100).round()} %',
                ),
              ),
          ],
          onChanged: (value) => setState(() => evolution = value!),
        ),
        const Section('Gravure'),
        if (keepLegacyEngraving) ...[
          const Text(
            'Les anciennes valeurs de gravure sont conservées. Choisissez un type pour les remplacer.',
          ),
          const SizedBox(height: 12),
        ],
        DropdownButtonFormField<EngravingType>(
          isExpanded: true,
          initialValue: engravingType,
          decoration: const InputDecoration(labelText: 'Type de gravure'),
          items: [
            for (final type in EngravingType.values)
              DropdownMenuItem(value: type, child: Text(type.label)),
          ],
          onChanged: (value) => setState(() {
            engravingType = value!;
            keepLegacyEngraving = false;
          }),
        ),
        if (engravingType != EngravingType.none) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: engravingGrade,
            decoration: const InputDecoration(labelText: 'Grade de gravure'),
            items: [
              for (final grade in engravingGrades.keys)
                DropdownMenuItem(value: grade, child: Text(grade)),
            ],
            onChanged: (value) => setState(() => engravingGrade = value!),
          ),
          Builder(
            builder: (context) {
              final rate = engravingGrades[engravingGrade]!;
              String pct(double value) => value
                  .toStringAsFixed(4)
                  .replaceFirst(RegExp(r'\.?0+$'), '')
                  .replaceAll('.', ',');
              final description = switch (engravingType) {
                EngravingType.attack =>
                  '+${pct(rate)} % ATK · −${pct(rate)} % PV',
                EngravingType.hp => '+${pct(rate)} % PV · −${pct(rate)} % ATK',
                EngravingType.ability =>
                  '+${pct(rate * 2)} % capacité · −${pct(rate / 2)} % ATK et PV',
                EngravingType.none => '',
              };
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(description),
              );
            },
          ),
        ],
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
                evolution: evolution,
                abilities: abilities,
                engravingType: engravingType,
                engravingGrade: engravingType == EngravingType.none
                    ? null
                    : engravingGrade,
                engravingAbility: keepLegacyEngraving
                    ? widget.fighter!.engravingAbility
                    : 0,
                engravingAttack: keepLegacyEngraving
                    ? widget.fighter!.engravingAttack
                    : 0,
                engravingHp: keepLegacyEngraving
                    ? widget.fighter!.engravingHp
                    : 0,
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
