import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/library.dart';
import '../domain/models.dart';
import 'ability_catalog.dart';
import 'common.dart';

class LoadoutTab extends ConsumerStatefulWidget {
  const LoadoutTab({required this.locations, super.key});
  final bool locations;

  @override
  ConsumerState<LoadoutTab> createState() => _LoadoutTabState();
}

class _LoadoutTabState extends ConsumerState<LoadoutTab> {
  bool get locations => widget.locations;

  Future<void> setQuantity(LoadoutBonus item, int quantity) async {
    try {
      await ref
          .read(libraryProvider.notifier)
          .setItemQuantity(item.id, quantity);
    } catch (_) {
      if (mounted) {
        toast(context, 'Impossible d’enregistrer le statut de l’objet.');
      }
    }
  }

  Future<void> edit([LoadoutBonus? current]) async {
    final isLocation = locations;
    final result = await editor<LoadoutBonus>(
      context,
      isLocation
          ? (current == null ? 'Nouveau lieu' : 'Modifier le lieu')
          : (current == null ? 'Nouvel objet' : 'Modifier l’objet'),
      _LoadoutEditor(
        current,
        isLocation: isLocation,
        worlds: ref.read(libraryProvider).worlds,
      ),
    );
    if (!mounted || result == null) return;
    final library = ref.read(libraryProvider);
    final entries = isLocation ? library.locations : library.items;
    final updated = [
      for (final entry in entries)
        if (entry.id == result.id) result else entry,
      if (current == null) result,
    ];
    await save(
      isLocation
          ? library.copy(locations: updated)
          : library.copy(items: updated),
    );
  }

  Future<void> remove(LoadoutBonus entry) async {
    final isLocation = locations;
    final approved = await confirm(
      context,
      'Supprimer ${entry.name} ?',
      isLocation
          ? 'Le lieu sera retiré du catalogue et des équipes qui l’utilisent.'
          : 'L’objet sera retiré du catalogue et des équipes qui l’utilisent.',
    );
    if (!mounted || !approved) return;
    final library = ref.read(libraryProvider);
    await save(
      isLocation
          ? library.copy(
              locations: library.locations
                  .where((location) => location.id != entry.id)
                  .toList(),
              teams: [
                for (final team in library.teams)
                  team.locationId == entry.id ? team.withLocation(null) : team,
              ],
            )
          : library.copy(
              items: library.items
                  .where((item) => item.id != entry.id)
                  .toList(),
              teams: [
                for (final team in library.teams)
                  team.withItems({
                    for (final assignment in team.itemIds.entries)
                      if (assignment.value != entry.id)
                        assignment.key: assignment.value,
                  }),
              ],
            ),
    );
  }

  Future<void> save(Library library) async {
    try {
      await ref.read(libraryProvider.notifier).save(library);
    } catch (_) {
      if (mounted) {
        toast(context, 'Impossible d’enregistrer les modifications.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final entries = locations ? library.locations : library.items;
    return PageBody(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: edit,
            icon: const Icon(Icons.add),
            label: Text(locations ? 'Créer un lieu' : 'Créer un objet'),
          ),
        ),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          Box(
            child: Text(
              locations
                  ? 'Les lieux se sélectionnent dans Équipes ou Simulation.'
                  : 'Équipe tes objets depuis Équipes ou Simulation.',
            ),
          ),
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                title: Text(entry.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.world.isEmpty && entry.rarity.isEmpty
                          ? entry.abilities
                                .map((ability) => ability.name)
                                .join(' · ')
                          : [
                              if (entry.world.isNotEmpty) entry.world,
                              if (entry.rarity.isNotEmpty) entry.rarity,
                            ].join(' · '),
                    ),
                    if (!locations) ...[
                      const SizedBox(height: 8),
                      FilterChip(
                        key: ValueKey('owned-item-${entry.id}'),
                        label: const Text('Possédé'),
                        avatar: Icon(
                          entry.owned
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          size: 18,
                        ),
                        showCheckmark: false,
                        selected: entry.owned,
                        onSelected: (value) =>
                            setQuantity(entry, value ? 1 : 0),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                    if (!locations && entry.owned)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Retirer un exemplaire',
                            onPressed: () =>
                                setQuantity(entry, entry.quantity - 1),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Text(
                            '${entry.quantity} ${entry.quantity == 1 ? 'exemplaire' : 'exemplaires'}',
                          ),
                          IconButton(
                            tooltip: 'Ajouter un exemplaire',
                            onPressed: () =>
                                setQuantity(entry, entry.quantity + 1),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                  ],
                ),
                onTap: () => edit(entry),
                trailing: IconButton(
                  tooltip: 'Supprimer ${entry.name}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => remove(entry),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _LoadoutEditor extends StatefulWidget {
  const _LoadoutEditor(
    this.current, {
    required this.isLocation,
    required this.worlds,
  });
  final LoadoutBonus? current;
  final bool isLocation;
  final List<String> worlds;

  @override
  State<_LoadoutEditor> createState() => _LoadoutEditorState();
}

class _LoadoutEditorState extends State<_LoadoutEditor> {
  final form = GlobalKey<FormState>();
  late String name = widget.current?.name ?? '';
  late final List<Ability> abilities = [...?widget.current?.abilities];
  late String attackModifier = _percentText(
    (widget.isLocation
            ? widget.current?.locationBonusAttack
            : widget.current?.attackModifier) ??
        0,
  );
  late String hpModifier = _percentText(
    (widget.isLocation
            ? widget.current?.locationBonusHp
            : widget.current?.hpModifier) ??
        0,
  );
  late final world = TextEditingController(
    text:
        (widget.isLocation
            ? widget.current?.locationBonusWorld
            : widget.current?.world) ??
        '',
  );
  final worldFocus = FocusNode();

  @override
  void dispose() {
    world.dispose();
    worldFocus.dispose();
    super.dispose();
  }

  String _percentText(double value) => (value * 100)
      .toStringAsFixed(8)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceAll('.', ',');

  Future<void> editAbility([int? index]) async {
    final result = await editor<Ability>(
      context,
      'Capacité',
      abilityForm(index == null ? null : abilities[index]),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (index == null) {
        abilities.add(result);
      } else {
        abilities[index] = result;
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
          onChanged: (value) => name = value,
        ),
        if (widget.isLocation)
          const Text(
            'Chaque personnage reçoit les capacités du lieu. Choisis la cible « Lanceur » pour un bonus individuel sur chaque carte.',
            style: TextStyle(color: muted),
          ),
        ...[
          Autocomplete<String>(
            textEditingController: world,
            focusNode: worldFocus,
            optionsBuilder: (input) {
              final query = searchableText(input.text);
              if (query.isEmpty) return const <String>[];
              return widget.worlds.where(
                (name) =>
                    name != input.text &&
                    searchableText(name).startsWith(query),
              );
            },
            onSelected: (_) => worldFocus.unfocus(),
            fieldViewBuilder: (context, controller, focus, submit) => Field(
              widget.isLocation
                  ? 'Univers des bonus du lieu'
                  : 'Univers de l’objet',
              controller: controller,
              focusNode: focus,
              hint: 'Facultatif',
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
                          selection: TextSelection.collapsed(
                            offset: name.length,
                          ),
                        );
                      },
                    ),
            ),
          ),
          if (!widget.isLocation)
            const Text(
              'Un personnage du même univers gagne 4 % d’ATK.',
              style: TextStyle(color: muted),
            ),
          const Section('Modification des statistiques'),
          Field(
            widget.isLocation ? 'Bonus d’ATK (%)' : 'Modification d’ATK (%)',
            value: attackModifier,
            hint: widget.isLocation
                ? 'Ex. 10 pour augmenter l’ATK de 10 %'
                : 'Ex. -12 pour réduire l’ATK de 12 %',
            validation: Validation.number,
            min: widget.isLocation ? 0 : -100,
            onChanged: (value) => setState(() => attackModifier = value),
          ),
          Field(
            widget.isLocation
                ? 'Bonus de PV max (%)'
                : 'Modification des PV max (%)',
            value: hpModifier,
            hint: widget.isLocation
                ? 'Ex. 10 pour augmenter les PV max de 10 %'
                : 'Ex. -6 pour réduire les PV max de 6 %',
            validation: Validation.number,
            min: widget.isLocation ? 0 : -100,
            onChanged: (value) => setState(() => hpModifier = value),
          ),
        ],
        if (widget.current case final entry?) ...[
          if (widget.isLocation && entry.attackModifier != 0)
            Text('${pct(entry.attackModifier)} ATK'),
          if (widget.isLocation && entry.hpModifier != 0)
            Text('${pct(entry.hpModifier)} PV max'),
          if (widget.isLocation && entry.worldAttack != 0)
            Text('${entry.world} · +${pct(entry.worldAttack)} ATK'),
        ],
        const Section('Capacités'),
        for (final (index, ability) in abilities.indexed)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              title: Text(ability.name),
              subtitle: Text(ability.description),
              onTap: () => editAbility(index),
              trailing: IconButton(
                tooltip: 'Retirer ${ability.name}',
                onPressed: () => setState(() => abilities.removeAt(index)),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        TextButton.icon(
          onPressed: editAbility,
          icon: const Icon(Icons.add),
          label: const Text('Ajouter une capacité'),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            final attack = (parseNumber(attackModifier) ?? 0) / 100;
            final hp = (parseNumber(hpModifier) ?? 0) / 100;
            final enteredWorld = world.text.trim();
            final selectedWorld =
                widget.worlds
                    .where(
                      (name) =>
                          name.toLowerCase() == enteredWorld.toLowerCase(),
                    )
                    .firstOrNull ??
                enteredWorld;
            if (widget.isLocation &&
                selectedWorld.isEmpty &&
                (attack != 0 || hp != 0)) {
              toast(
                context,
                'Choisis l’univers auquel les bonus s’appliquent.',
              );
              return;
            }
            final worldBonus = selectedWorld.isEmpty ? 0.0 : .04;
            Navigator.pop(
              context,
              widget.current?.copy(
                    name: name.trim(),
                    abilities: List.of(abilities),
                    attackModifier: widget.isLocation ? null : attack,
                    hpModifier: widget.isLocation ? null : hp,
                    world: widget.isLocation ? null : selectedWorld,
                    worldAttack: widget.isLocation ? null : worldBonus,
                    locationBonusWorld: widget.isLocation
                        ? selectedWorld
                        : null,
                    locationBonusAttack: widget.isLocation ? attack : null,
                    locationBonusHp: widget.isLocation ? hp : null,
                  ) ??
                  LoadoutBonus(
                    newId(),
                    name.trim(),
                    List.of(abilities),
                    attackModifier: widget.isLocation ? 0 : attack,
                    hpModifier: widget.isLocation ? 0 : hp,
                    world: widget.isLocation ? '' : selectedWorld,
                    worldAttack: widget.isLocation ? 0 : worldBonus,
                    locationBonusWorld: widget.isLocation ? selectedWorld : '',
                    locationBonusAttack: widget.isLocation ? attack : 0,
                    locationBonusHp: widget.isLocation ? hp : 0,
                  ),
            );
          },
          child: Text(
            widget.isLocation ? 'Enregistrer le lieu' : 'Enregistrer l’objet',
          ),
        ),
      ],
    ),
  );
}
