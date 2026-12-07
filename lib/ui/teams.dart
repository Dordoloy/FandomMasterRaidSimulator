import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/library.dart';
import '../domain/models.dart';
import 'common.dart';

class TeamsScreen extends ConsumerWidget {
  const TeamsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final store = ref.read(libraryProvider.notifier);
    Future<void> editTeam([Team? original]) async {
      final team = await editor<Team>(
        context,
        original == null ? 'Nouvelle équipe' : 'Modifier l’équipe',
        TeamEditor(
          library.cards,
          original,
          locations: library.locations,
          items: library.items,
        ),
      );
      if (team == null || !context.mounted) return;
      final latest = ref.read(libraryProvider);
      await store.save(
        latest.copy(
          teams: [
            for (final t in latest.teams)
              if (t.id == team.id) team else t,
            if (original == null) team,
          ],
        ),
      );
    }

    Future<void> action(String action, Team team) async {
      if (action == 'edit') return editTeam(team);
      if (action == 'delete' &&
          !await confirm(
            context,
            'Supprimer ${team.name} ?',
            'La composition sera retirée de vos équipes.',
          )) {
        return;
      }
      if (!context.mounted) return;
      final latest = ref.read(libraryProvider);
      await store.save(
        latest.copy(
          teams: action == 'delete'
              ? latest.teams.where((t) => t.id != team.id).toList()
              : [
                  ...latest.teams,
                  Team(
                    newId(),
                    '${team.name} (copie)',
                    team.members,
                    locks: team.locks,
                    locationId: team.locationId,
                    itemIds: team.itemIds,
                  ),
                ],
        ),
      );
    }

    return PageBody(
      children: [
        Heading(
          'Équipes',
          'Composez une ligne de cinq cartes et testez l’effet de leur ordre.',
          action: FilledButton.icon(
            onPressed: library.cards.length < 5 ? null : editTeam,
            icon: const Icon(Icons.add),
            label: const Text('Créer une équipe'),
          ),
        ),
        if (library.cards.length < 5)
          const Box(
            child: Text(
              'Ajoutez au moins cinq cartes distinctes à votre collection.',
            ),
          ),
        if (library.teams.isEmpty)
          const Box(child: Text('Aucune composition enregistrée.')),
        for (final team in library.teams)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Box(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          team.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Actions pour ${team.name}',
                        onSelected: (a) => action(a, team),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Modifier')),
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
                  if (library.location(team.locationId) case final location?)
                    Text(
                      'Lieu · ${location.name}',
                      style: const TextStyle(color: muted),
                    ),
                  Lineup(library.resolve(team), locks: team.locks),
                  SynergySummary(library.resolve(team), library.synergies),
                  const SizedBox(height: 6),
                  Text(
                    '${fmt(library.resolve(team).fold(0.0, (sum, f) => sum + f.attack))} ATK de base',
                    style: const TextStyle(color: muted),
                  ),
                ],
              ),
            ),
          ),
        const Section('Synergies communes aux univers'),
        for (var i = 0; i < library.synergies.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              title: Text(
                '${library.synergies[i].slots} cartes du même univers',
              ),
              subtitle: Text(
                '+ ${pct(library.synergies[i].attack)} ATK · ${library.synergies[i].everyone ? 'équipe entière' : 'même univers'}',
              ),
              onTap: () => editSynergy(context, ref, i),
              trailing: IconButton(
                tooltip: 'Retirer le palier',
                onPressed: () async {
                  final l = ref.read(libraryProvider);
                  await store.save(
                    l.copy(synergies: [...l.synergies]..removeAt(i)),
                  );
                },
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => editSynergy(context, ref),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter un palier'),
          ),
        ),
      ],
    );
  }

  Future<void> editSynergy(
    BuildContext context,
    WidgetRef ref, [
    int? index,
  ]) async {
    final before = ref.read(libraryProvider);
    final rule = await editor<Synergy>(
      context,
      'Palier de synergie',
      SynergyEditor(index == null ? null : before.synergies[index]),
    );
    if (rule == null || !context.mounted) return;
    final l = ref.read(libraryProvider);
    final rules = [
      for (final (i, existing) in l.synergies.indexed)
        if (i != index && existing.slots != rule.slots) existing,
      rule,
    ]..sort((a, b) => a.slots.compareTo(b.slots));
    await ref.read(libraryProvider.notifier).save(l.copy(synergies: rules));
  }
}

class Lineup extends StatelessWidget {
  const Lineup(this.cards, {this.locks = const {}, super.key});
  final List<Fighter> cards;
  final Set<String> locks;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 8,
    children: [
      for (var i = 0; i < cards.length; i++)
        Chip(
          avatar: FighterGlyph(cards[i], size: 24),
          label: Text(
            '${i + 1}. ${cards[i].name}${locks.contains(cards[i].id) ? ' · 🔒' : ''}',
          ),
        ),
    ],
  );
}

class SynergySummary extends StatelessWidget {
  const SynergySummary(this.cards, this.rules, {super.key});
  final List<Fighter> cards;
  final List<Synergy> rules;
  @override
  Widget build(BuildContext context) {
    final active = activeSynergies(cards, rules);
    if (active.isEmpty) {
      return const Text(
        'Aucune synergie active',
        style: TextStyle(color: muted),
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        for (final s in active)
          Text(
            '${s.world} ${s.slots} · + ${pct(s.attack)} ATK${s.everyone ? ' équipe' : ''}',
            style: const TextStyle(color: mint, fontWeight: FontWeight.w600),
          ),
      ],
    );
  }
}

Future<Fighter?> pickTeamCard(
  BuildContext context,
  List<Fighter> available, {
  required String title,
}) {
  return showModalBottomSheet<Fighter>(
    context: context,
    showDragHandle: true,
    useRootNavigator: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: available.length,
              itemBuilder: (context, index) {
                final card = available[index];
                return ListTile(
                  leading: FighterGlyph(card),
                  title: Text(card.name),
                  subtitle: Text('${card.world} · ${fmt(card.attack)} ATK'),
                  onTap: () => Navigator.pop(context, card),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

Future<String?> pickTeamItem(
  BuildContext context,
  Fighter card,
  List<LoadoutBonus> items,
  String? selected,
) => showModalBottomSheet<String>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Objet de ${card.name}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              final item = index == 0 ? null : items[index - 1];
              return ListTile(
                title: Text(item?.name ?? 'Aucun objet'),
                trailing: selected == item?.id
                    ? const Icon(Icons.check, color: mint)
                    : null,
                onTap: () => Navigator.pop(context, item?.id ?? ''),
              );
            },
          ),
        ),
      ],
    ),
  ),
);

class TeamEditor extends StatefulWidget {
  const TeamEditor(
    this.cards,
    this.team, {
    this.locations = const [],
    this.items = const [],
    super.key,
  });
  final List<LoadoutBonus> locations, items;
  final List<Fighter> cards;
  final Team? team;
  @override
  State<TeamEditor> createState() => _TeamEditorState();
}

class _TeamEditorState extends State<TeamEditor> {
  final form = GlobalKey<FormState>();
  late String name;
  late List<String> ids;
  late Set<String> locks;
  late String? locationId;
  late final Map<String, String> itemIds;
  @override
  void initState() {
    super.initState();
    name = widget.team?.name ?? '';
    ids = [...?widget.team?.members];
    locks = {...?widget.team?.locks};
    locationId = widget.team?.locationId;
    itemIds = {...?widget.team?.itemIds};
  }

  Future<void> pick([int? index]) async {
    final available = widget.cards.where((f) => !ids.contains(f.id)).toList();
    if (available.isEmpty) return;
    final picked = await pickTeamCard(
      context,
      available,
      title: index == null ? 'Ajouter une carte' : 'Remplacer la carte',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (index == null) {
        ids.add(picked.id);
      } else {
        locks.remove(ids[index]);
        itemIds.remove(ids[index]);
        ids[index] = picked.id;
      }
    });
  }

  Future<void> equip(Fighter card) async {
    final picked = await pickTeamItem(
      context,
      card,
      widget.items,
      itemIds[card.id],
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (picked.isEmpty) {
        itemIds.remove(card.id);
      } else {
        itemIds[card.id] = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cards = {for (final f in widget.cards) f.id: f};
    return Form(
      key: form,
      child: PageBody(
        children: [
          Field(
            'Nom de l’équipe',
            value: name,
            validation: Validation.text,
            onChanged: (v) => name = v,
          ),
          LoadoutChoice(
            'Lieu de l’équipe',
            'Aucun lieu',
            locationId,
            widget.locations,
            (value) => setState(() => locationId = value),
          ),
          Section('Ordre de combat · ${ids.length}/5'),
          ReorderableListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: ids.length,
            onReorder: (from, to) => setState(
              () => ids.insert(to > from ? to - 1 : to, ids.removeAt(from)),
            ),
            itemBuilder: (context, i) {
              final f = cards[ids[i]]!;
              return Card(
                key: ValueKey(f.id),
                margin: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(
                    start: 10,
                    end: 4,
                  ),
                  horizontalTitleGap: 8,
                  leading: FighterGlyph(f, size: 38),
                  title: Text('${i + 1}. ${f.name}'),
                  subtitle: Text(
                    widget.items.isEmpty
                        ? f.role
                        : 'Objet · ${widget.items.where((entry) => entry.id == itemIds[f.id]).firstOrNull?.name ?? 'Aucun'}',
                  ),
                  onTap: widget.items.isEmpty ? null : () => equip(f),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: locks.contains(f.id)
                            ? 'Déverrouiller la position'
                            : 'Verrouiller la position',
                        onPressed: () => setState(
                          () => locks.contains(f.id)
                              ? locks.remove(f.id)
                              : locks.add(f.id),
                        ),
                        icon: Icon(
                          locks.contains(f.id) ? Icons.lock : Icons.lock_open,
                          size: 18,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Modifier la position',
                        onSelected: (action) {
                          if (action == 'replace') {
                            pick(i);
                          } else {
                            setState(() {
                              final removed = ids.removeAt(i);
                              locks.remove(removed);
                              itemIds.remove(removed);
                            });
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'replace',
                            child: Text('Remplacer'),
                          ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text('Retirer'),
                          ),
                        ],
                      ),
                      ReorderableDragStartListener(
                        index: i,
                        child: Tooltip(
                          message: 'Déplacer ${f.name}',
                          child: const SizedBox.square(
                            dimension: kMinInteractiveDimension,
                            child: Center(child: Icon(Icons.drag_handle)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (ids.length < 5)
            TextButton.icon(
              onPressed: pick,
              icon: const Icon(Icons.add),
              label: const Text('Ajouter une carte'),
            ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: ids.length != 5
                ? null
                : () {
                    if (form.currentState!.validate()) {
                      Navigator.pop(
                        context,
                        Team(
                          widget.team?.id ?? newId(),
                          name.trim(),
                          ids,
                          locks: locks,
                          locationId: locationId,
                          itemIds: Map.of(itemIds),
                        ),
                      );
                    }
                  },
            child: const Text('Enregistrer l’équipe'),
          ),
        ],
      ),
    );
  }
}

class SynergyEditor extends StatefulWidget {
  const SynergyEditor(this.synergy, {super.key});
  final Synergy? synergy;
  @override
  State<SynergyEditor> createState() => _SynergyEditorState();
}

class _SynergyEditorState extends State<SynergyEditor> {
  final form = GlobalKey<FormState>();
  late String slots = (widget.synergy?.slots ?? 4).toString(),
      bonus = (widget.synergy?.attack ?? .05).toString();
  late bool everyone = widget.synergy?.everyone ?? true;
  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: PageBody(
      children: [
        Field(
          'Cartes du même univers requises',
          value: slots,
          validation: Validation.number,
          min: 1,
          max: 5,
          integer: true,
          onChanged: (v) => slots = v,
        ),
        Field(
          'Bonus d’ATK (0,05 pour 5 %)',
          value: bonus,
          validation: Validation.number,
          onChanged: (v) => bonus = v,
        ),
        SwitchListTile(
          title: const Text('S’applique à toute l’équipe'),
          value: everyone,
          onChanged: (v) => setState(() => everyone = v),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(
                context,
                Synergy.allWorlds(
                  parseNumber(slots)!.toInt(),
                  parseNumber(bonus)!,
                  everyone: everyone,
                ),
              );
            }
          },
          child: const Text('Enregistrer le palier'),
        ),
      ],
    ),
  );
}
