import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/ability_catalog_store.dart';
import '../data/library.dart';
import '../domain/models.dart';
import 'collection.dart' show AverageFields;
import 'ability_catalog.dart';
import 'common.dart';

const presets = {
  'Facile': Raid(waves: 2, growth: .08),
  'Intermédiaire': Raid(),
  'Difficile': Raid(waves: 5, growth: .16),
  'Très difficile': Raid(waves: 7, growth: .20),
};
const raidNumbers = <String, (String, num, num, bool)>{
  'enemies': ('Ennemis par vague', 1, 50, true),
  'enemyAttack': ('ATK ennemie', 0, 1000000, false),
  'enemyHp': ('PV max ennemis', 1, 1000000, false),
  'defense': ('Défense ennemie', 0, 1000000, false),
  'waves': ('Vagues simulées', 1, 100, true),
  'turns': ('Tours maximum', 1, 5000, true),
  'growth': ('Progression par vague (0,12 pour 12 %)', 0, 3, false),
  'seed': ('Seed', 0, 2147483647, true),
};
const raidFlags = {
  'enemyFirst': 'L’ennemi attaque en premier',
  'multiplicative': 'Bonus d’ATK multiplicatifs',
  'areaCrit': 'Les dégâts de zone bénéficient du critique',
  'counterCrit': 'Critiques sur les contre-attaques',
  'lethalCounter': 'Contre-attaque après un coup mortel',
  'burnStacks': 'Brûlures cumulables',
  'burnPersists': 'La brûlure persiste après la mort du lanceur',
  'reserveSupport': 'Support depuis la réserve',
  'lateTransform': 'Vérifier le seuil après les réactions au coup',
  'auraPersists': 'Les bonus persistent après la mort du lanceur',
  'reserveHeal': 'Soins vers la réserve',
  'growthBefore': 'Autoriser l’ATK progressive avant transformation',
  'overflow': 'Transférer les dégâts directs excédentaires',
};

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({this.backupOnly = false, super.key});
  final bool backupOnly;
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final form = GlobalKey<FormState>();
  late Json draft;
  late Map<String, double> averages;
  late Map<int, Map<String, double>> positional;
  late List<Ability> abilities;
  String profile = '', profileName = '';
  int generation = 0;
  @override
  void initState() {
    super.initState();
    load(ref.read(libraryProvider));
  }

  void load(Library library) {
    draft = library.raid.toJson();
    abilities = [...library.raid.abilities];
    averages = {...library.averages.global};
    positional = library.averages.positions.map((k, v) => MapEntry(k, {...v}));
    generation++;
  }

  Raid readRaid() => Raid.fromJson({
    ...draft,
    'abilities': abilities.map((a) => a.toJson()).toList(),
  });
  Future<void> save({bool asProfile = false}) async {
    if (!form.currentState!.validate()) return;
    if (asProfile && profileName.trim().isEmpty) {
      toast(context, 'Renseignez un nom de profil.');
      return;
    }
    final library = ref.read(libraryProvider);
    final raid = readRaid();
    await ref
        .read(libraryProvider.notifier)
        .save(
          library.copy(
            raid: raid,
            averages: Averages(
              global: {...averages},
              positions: positional.map((k, v) => MapEntry(k, {...v})),
            ),
            profiles: asProfile
                ? {...library.profiles, profileName.trim(): raid}
                : null,
          ),
        );
    if (mounted) {
      toast(
        context,
        asProfile ? 'Profil enregistré' : 'Paramètres enregistrés',
      );
    }
  }

  Future<void> importData() async {
    Library library;
    try {
      // Some document providers label JSON files as text or octet-stream.
      final file = await FilePicker.pickFile(type: FileType.any);
      if (!mounted || file == null) return;
      library = Library.parse(utf8.decode(await file.readAsBytes()));
    } catch (error) {
      if (mounted) toast(context, 'Fichier invalide ou inaccessible.');
      return;
    }
    try {
      if (!mounted ||
          !await confirm(
            context,
            'Importer la sauvegarde ?',
            'Les cartes, objets, lieux et équipes seront ajoutés. Les éléments de même identifiant seront remplacés par ceux du fichier. Les profils de même nom et les paliers de synergie correspondants seront aussi remplacés. Les réglages de raid et les moyennes actuels seront conservés.',
          )) {
        return;
      }
      if (!mounted) return;
      library = ref.read(libraryProvider).mergeImport(library);
      await ref.read(libraryProvider.notifier).save(library);
      if (mounted) {
        setState(() => load(library));
        toast(context, 'Sauvegarde importée');
      }
    } catch (error) {
      if (mounted) {
        toast(context, 'Impossible d’enregistrer la sauvegarde importée.');
      }
    }
  }

  Future<void> exportData() async {
    final json = ref.read(libraryProvider).export();
    try {
      final path = await FilePicker.saveFile(
        fileName: 'raid-simulator.json',
        bytes: Uint8List.fromList(utf8.encode(json)),
        mimeType: 'application/json',
      );
      if (path != null && mounted) toast(context, 'Sauvegarde exportée');
    } catch (_) {
      if (mounted) toast(context, 'Impossible d’exporter la sauvegarde.');
    }
  }

  Future<void> enemyEffect([int? index]) async {
    final ability = await editor<Ability>(
      context,
      'Capacité ennemie',
      abilityForm(index == null ? null : abilities[index]),
    );
    if (ability == null || !mounted) return;
    setState(() {
      if (index == null) {
        abilities.add(ability);
      } else {
        abilities[index] = ability;
      }
    });
  }

  Widget backupControls(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 6,
    children: [
      OutlinedButton.icon(
        onPressed: importData,
        icon: const Icon(Icons.file_open),
        label: const Text('Importer JSON'),
      ),
      OutlinedButton.icon(
        onPressed: exportData,
        icon: const Icon(Icons.download),
        label: const Text('Exporter JSON'),
      ),
      TextButton(
        onPressed: () async {
          await Clipboard.setData(
            ClipboardData(text: ref.read(libraryProvider).export()),
          );
          if (context.mounted) toast(context, 'JSON copié');
        },
        child: const Text('Copier le JSON'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    if (widget.backupOnly) {
      return PageBody(
        children: [
          const Heading(
            'Sauvegarde locale',
            'Transférez votre collection et vos équipes avec un fichier JSON.',
          ),
          Box(child: backupControls(context)),
          const _AbilityCatalogSettings(),
        ],
      );
    }
    final profiles = {...presets, ...library.profiles};
    return Form(
      key: form,
      child: PageBody(
        children: [
          const Heading(
            'Paramètres du raid',
            'Les règles et statistiques par défaut sont des hypothèses de simulation.',
          ),
          Choice(
            'Profil',
            profile,
            {'': 'Réglages actuels', for (final p in profiles.keys) p: p},
            (v) => setState(() {
              profile = v ?? '';
              draft = (profiles[profile] ?? library.raid).toJson();
              abilities = [...(profiles[profile] ?? library.raid).abilities];
              generation++;
            }),
          ),
          for (final entry in raidNumbers.entries)
            Field(
              entry.value.$1,
              key: ValueKey((entry.key, generation)),
              value: draft[entry.key]?.toString() ?? '',
              hint: switch (entry.key) {
                'enemyAttack' =>
                  '${pct(CombatRules.enemyAttackMultiplier)} de l’ATK moyenne de référence',
                'enemyHp' => 'Égaux à l’ATK ennemie par défaut',
                _ => null,
              },
              validation: Validation.number,
              min: entry.value.$2,
              max: entry.value.$3,
              integer: entry.value.$4,
              onChanged: (v) => draft[entry.key] = parseNumber(v),
            ),
          ExpansionTile(
            title: const Text('Règles de combat'),
            children: [
              for (final flag in raidFlags.entries)
                SwitchListTile(
                  title: Text(flag.value),
                  value: draft[flag.key] == true,
                  onChanged: (v) => setState(() => draft[flag.key] = v),
                ),
            ],
          ),
          ExpansionTile(
            title: const Text('Capacités ennemies'),
            children: [
              for (var i = 0; i < abilities.length; i++)
                ListTile(
                  title: Text(abilities[i].name),
                  subtitle: Text(abilities[i].description),
                  onTap: () => enemyEffect(i),
                  trailing: IconButton(
                    tooltip: 'Retirer',
                    onPressed: () => setState(() => abilities.removeAt(i)),
                    icon: const Icon(Icons.close),
                  ),
                ),
              TextButton.icon(
                onPressed: enemyEffect,
                icon: const Icon(Icons.add),
                label: const Text('Ajouter une capacité'),
              ),
            ],
          ),
          const Section('Hypothèses théoriques'),
          ExpansionTile(
            key: ValueKey(('global', generation)),
            title: const Text('Valeurs globales'),
            children: [AverageFields(averages)],
          ),
          for (var i = 0; i < 5; i++)
            ExpansionTile(
              key: ValueKey((i, generation)),
              title: Text('Position ${i + 1}'),
              children: [AverageFields(positional.putIfAbsent(i, () => {}))],
            ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: save,
            child: const Text('Enregistrer les paramètres'),
          ),
          const Section('Enregistrer un profil de raid'),
          Field(
            'Nom du profil',
            value: profileName,
            onChanged: (v) => profileName = v,
          ),
          OutlinedButton(
            onPressed: () => save(asProfile: true),
            child: const Text('Enregistrer le profil'),
          ),
          const Section('Sauvegarde locale'),
          backupControls(context),
        ],
      ),
    );
  }
}

class _AbilityCatalogSettings extends ConsumerStatefulWidget {
  const _AbilityCatalogSettings();

  @override
  ConsumerState<_AbilityCatalogSettings> createState() =>
      _AbilityCatalogSettingsState();
}

class _AbilityCatalogSettingsState
    extends ConsumerState<_AbilityCatalogSettings> {
  late final source = TextEditingController(
    text: AbilityCatalogStore.publishedLink(
      ref.read(abilityCatalogProvider).snapshot,
    ),
  );

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (snapshot: snapshot, loading: loading, error: error) = ref.watch(
      abilityCatalogProvider,
    );
    final updatedAt = snapshot.updatedAt?.toLocal();
    final localizations = MaterialLocalizations.of(context);
    return Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Section('Catalogue de capacités'),
          Text(
            updatedAt == null
                ? '${snapshot.abilities.length} capacités intégrées'
                : '${snapshot.abilities.length} capacités · '
                      '${localizations.formatCompactDate(updatedAt)} '
                      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(updatedAt))}',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: source,
            enabled: !loading,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Lien de publication CSV (facultatif)',
              helperText:
                  'Laisse vide pour utiliser la feuille Google Sheets prévue.',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: loading
                ? null
                : () => ref
                      .read(abilityCatalogProvider.notifier)
                      .refresh(source: source.text),
            icon: const Icon(Icons.sync),
            label: Text(
              loading ? 'Synchronisation…' : 'Synchroniser le catalogue',
            ),
          ),
          if (error != null)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }
}

class CalibrationScreen extends ConsumerWidget {
  const CalibrationScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final observations = library.observations;
    final perPosition = <int, Map<String, double>>{};
    for (var i = 0; i < 5; i++) {
      if (observations.isEmpty) break;
      final enemies = observations
          .map((o) => o.enemies[i])
          .whereType<double>()
          .toList();
      perPosition[i] = {
        'attacks':
            observations.fold(0.0, (sum, o) => sum + o.attacks[i]) /
            observations.length,
        if (enemies.isNotEmpty)
          'enemies': enemies.reduce((a, b) => a + b) / enemies.length,
      };
    }
    Future<void> add() async {
      final observation = await editor<Observation>(
        context,
        'Relever un raid',
        ObservationEditor(library),
      );
      if (observation == null || !context.mounted) return;
      final l = ref.read(libraryProvider);
      await ref
          .read(libraryProvider.notifier)
          .save(l.copy(observations: [...l.observations, observation]));
    }

    return PageBody(
      children: [
        Heading(
          'Calibration',
          'Enregistrez vos combats observés pour ajuster les moyennes théoriques.',
          action: FilledButton.icon(
            onPressed: library.teams.isEmpty ? null : add,
            icon: const Icon(Icons.add),
            label: const Text('Relever un raid'),
          ),
        ),
        if (observations.isEmpty) const Box(child: Text('Aucun raid observé.')),
        if (observations.isNotEmpty) ...[
          const Section('Moyennes observées'),
          for (final p in perPosition.entries)
            ListTile(
              title: Text('Position ${p.key + 1}'),
              subtitle: Text(
                '${fmt(p.value['attacks']!)} attaques · ${p.value['enemies'] == null ? 'Ennemis non renseignés' : '${fmt(p.value['enemies']!)} ennemis'}',
              ),
            ),
          FilledButton(
            onPressed: () async {
              final perCard = <String, Map<int, List<double>>>{};
              for (final observation in observations) {
                for (var i = 0; i < observation.members.length; i++) {
                  perCard
                      .putIfAbsent(observation.members[i], () => {})
                      .putIfAbsent(i, () => [])
                      .add(observation.attacks[i]);
                }
              }
              await ref
                  .read(libraryProvider.notifier)
                  .save(
                    library.copy(
                      averages: Averages(
                        global: library.averages.global,
                        positions: {
                          ...library.averages.positions,
                          for (final p in perPosition.entries)
                            p.key: {
                              ...?library.averages.positions[p.key],
                              ...p.value,
                            },
                        },
                      ),
                      cards: [
                        for (final fighter in library.cards)
                          Fighter.fromJson({
                            ...fighter.toJson(),
                            'positions': {
                              ...fighter.positions.map(
                                (k, v) => MapEntry('$k', v),
                              ),
                              for (final p
                                  in (perCard[fighter.id] ??
                                          <int, List<double>>{})
                                      .entries)
                                '${p.key}': {
                                  ...?fighter.positions[p.key],
                                  'attacks':
                                      p.value.reduce((a, b) => a + b) /
                                      p.value.length,
                                },
                            },
                          }),
                      ],
                    ),
                  );
              if (context.mounted) {
                toast(context, 'Moyennes appliquées au profil théorique');
              }
            },
            child: const Text('Appliquer au profil théorique'),
          ),
          const Section('Journal des observations'),
          for (final o in observations)
            Card(
              child: ExpansionTile(
                title: Text(o.name),
                subtitle: Text(
                  'Vague ${o.wave} · ${o.won ? 'Victoire' : 'Défaite'}',
                ),
                children: [
                  for (var i = 0; i < 5; i++)
                    ListTile(
                      title: Text(
                        library.cards
                                .where((f) => f.id == o.members[i])
                                .firstOrNull
                                ?.name ??
                            'Carte retirée',
                      ),
                      subtitle: Text(
                        '${fmt(o.attacks[i])} attaques'
                        '${o.enemies[i] == null ? '' : ' · ${fmt(o.enemies[i]!)} ennemis'}'
                        '${o.damage[i] == null ? '' : ' · ${fmt(o.damage[i]!)} dégâts'}'
                        '${o.enemyCounts.containsKey(i) ? ' · ${o.enemyCounts[i]!.join(' / ')} par attaque' : ''}',
                      ),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class ObservationEditor extends StatefulWidget {
  const ObservationEditor(this.library, {super.key});
  final Library library;
  @override
  State<ObservationEditor> createState() => _ObservationEditorState();
}

class _ObservationEditorState extends State<ObservationEditor> {
  final form = GlobalKey<FormState>();
  late Team team = widget.library.teams.first;
  final attacks = List.filled(5, '');
  final enemies = List.filled(5, '');
  final damage = List.filled(5, '');
  final enemyCounts = List.filled(5, '');
  String wave = '1';
  bool won = false;
  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: PageBody(
      children: [
        Choice(
          'Composition observée',
          team.id,
          {for (final t in widget.library.teams) t.id: t.name},
          (v) => setState(() {
            team = widget.library.teams.firstWhere((t) => t.id == v);
          }),
        ),
        Field(
          'Vague atteinte',
          value: wave,
          validation: Validation.number,
          integer: true,
          min: 1,
          onChanged: (v) => wave = v,
        ),
        SwitchListTile(
          title: const Text('Victoire'),
          value: won,
          onChanged: (v) => setState(() => won = v),
        ),
        for (final (i, f) in widget.library.resolve(team).indexed) ...[
          Section('${i + 1}. ${f.name}'),
          Field(
            'Attaques réalisées',
            value: attacks[i],
            validation: Validation.number,
            integer: true,
            onChanged: (v) => attacks[i] = v,
          ),
          Field(
            'Ennemis présents en moyenne',
            value: enemies[i],
            hint: 'Si connu',
            validation: Validation.number,
            onChanged: (v) => enemies[i] = v,
          ),
          Field(
            'Ennemis à chaque attaque',
            value: enemyCounts[i],
            hint: 'Ex. 5 / 4 / 3',
            onChanged: (v) => enemyCounts[i] = v,
          ),
          Field(
            'Dégâts constatés',
            value: damage[i],
            hint: 'Si connus',
            validation: Validation.number,
            onChanged: (v) => damage[i] = v,
          ),
        ],
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            final counts = <int, List<int>>{};
            for (var i = 0; i < 5; i++) {
              if (enemyCounts[i].trim().isEmpty) continue;
              final entries = enemyCounts[i]
                  .split('/')
                  .map((value) => int.tryParse(value.trim()))
                  .toList();
              if (entries.any((value) => value == null || value < 1) ||
                  entries.length > parseNumber(attacks[i])!) {
                toast(
                  context,
                  'Position ${i + 1} : saisissez un nombre d’ennemis par attaque observée, séparé par /.',
                );
                return;
              }
              counts[i] = entries.cast<int>();
            }
            Navigator.pop(
              context,
              Observation(
                team.name,
                team.members,
                attacks.map((n) => parseNumber(n)!).toList(),
                [
                  for (var i = 0; i < 5; i++)
                    if (counts[i] case final values?)
                      values.reduce((a, b) => a + b) / values.length
                    else
                      parseNumber(enemies[i]),
                ],
                damage.map(parseNumber).toList(),
                parseNumber(wave)!.toInt(),
                won,
                enemyCounts: counts,
              ),
            );
          },
          child: const Text('Enregistrer l’observation'),
        ),
      ],
    ),
  );
}
