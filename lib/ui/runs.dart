import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../data/library.dart';
import '../domain/models.dart';
import '../domain/optimization.dart';
import '../domain/simulation.dart';
import 'common.dart';
import 'teams.dart';

typedef BattleInput = (List<List<Fighter>>, Raid, List<Synergy>, int, bool);
List<Result> _simulate(BattleInput request) => [
  for (final cards in request.$1)
    const MonteCarloSimulationEngine().run(
      cards,
      request.$2,
      request.$3,
      request.$4,
      trace: request.$5,
    ),
];

class SimulationScreen extends ConsumerStatefulWidget {
  const SimulationScreen({super.key});
  @override
  ConsumerState<SimulationScreen> createState() => _SimulationScreenState();
}

class _SimulationScreenState extends ConsumerState<SimulationScreen> {
  final selected = <String>{};
  final form = GlobalKey<FormState>();
  final overrides = <String, double>{};
  bool average = true, busy = false;
  String samples = '1000', seed = '';
  List<(String, List<Fighter>, Result)> completed = [];
  int generation = 0;
  int? lastSeed;

  @override
  void initState() {
    super.initState();
    final l = ref.read(libraryProvider);
    if (l.teams.isNotEmpty) selected.add(l.teams.first.id);
  }

  void update(VoidCallback change) => setState(() {
    change();
    generation++;
    busy = false;
    completed = [];
    lastSeed = null;
  });

  Future<void> run(
    Library library,
    List<Team> teams, {
    bool trace = false,
    int? replay,
  }) async {
    if (!form.currentState!.validate()) return;
    final raid = library.raid.against(
      teams.expand(library.resolve).toSet(),
      overrideSeed: replay ?? parseNumber(seed)?.toInt(),
    );
    final versions = [
      for (final t in trace ? teams.take(1) : teams)
        (t.name, library.combatTeam(t)),
    ];
    final token = ++generation;
    setState(() => busy = true);
    try {
      final values = await compute(_simulate, (
        versions.map((v) => v.$2).toList(),
        raid,
        library.synergies,
        trace ? 1 : parseNumber(samples)!.toInt(),
        trace,
      ));
      if (!mounted || token != generation) return;
      setState(() {
        completed = [
          for (var i = 0; i < values.length; i++)
            (versions[i].$1, versions[i].$2, values[i]),
        ];
        lastSeed = raid.seed;
      });
    } catch (_) {
      if (mounted && token == generation) {
        toast(context, 'Impossible de terminer la simulation.');
      }
    } finally {
      if (mounted && token == generation) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final teams = library.teams.where((t) => selected.contains(t.id)).toList();
    final reference = teams.expand(library.resolve).toSet();
    final raid = library.raid.against(reference);
    final enemy = raid.enemyStats(reference);
    final averageConfig = Averages(
      global: {...library.averages.global, ...overrides},
      positions: library.averages.positions,
    );
    final results = average
        ? [
            for (final team in teams)
              (
                team.name,
                library.resolve(team),
                const AverageSimulationEngine().run(
                  library.combatTeam(team),
                  raid,
                  averageConfig,
                  library.synergies,
                ),
              ),
          ]
        : completed;
    final maxDamage = results.fold(
      0.0,
      (value, entry) => max(value, entry.$3.total.damage),
    );
    return Form(
      key: form,
      child: PageBody(
        children: [
          Heading(
            'Simulation',
            'Comparez vos compositions sous les mêmes conditions.',
            action: OutlinedButton.icon(
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.tune),
              label: const Text('Réglages du raid'),
            ),
          ),
          if (library.teams.isEmpty)
            const Box(
              child: Text(
                'Enregistrez une composition de cinq cartes dans Équipes.',
              ),
            ),
          if (library.teams.isNotEmpty) ...[
            const Section('Compositions à comparer'),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final t in library.teams)
                  FilterChip(
                    label: Text(t.name),
                    selected: selected.contains(t.id),
                    onSelected: (v) => update(
                      () => v ? selected.add(t.id) : selected.remove(t.id),
                    ),
                  ),
              ],
            ),
          ],
          const Section('Mode de simulation'),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: true,
                label: Text('Théorique'),
                icon: Icon(Icons.calculate_outlined),
              ),
              ButtonSegment(
                value: false,
                label: Text('Monte-Carlo'),
                icon: Icon(Icons.casino_outlined),
              ),
            ],
            selected: {average},
            onSelectionChanged: (v) => update(() => average = v.first),
          ),
          const SizedBox(height: 12),
          Box(
            child: Text(
              '${library.raid.enemies} ennemis par vague · ${fmt(enemy.hp)} PV · '
              '${fmt(enemy.attack)} ATK · ${library.raid.waves} vague(s) · ${library.raid.turns} tours max.'
              '${teams.any((t) => library.resolve(t).any((f) => f.hp == null)) ? '\nLes cartes sans PV renseignés utilisent leur ATK comme PV max.' : ''}',
            ),
          ),
          if (average) ...[
            const SizedBox(height: 12),
            const Text(
              'Les résultats théoriques estiment les dégâts et la progression sur une vague à partir des moyennes saisies.',
              style: TextStyle(color: muted),
            ),
            ExpansionTile(
              title: const Text('Hypothèses globales de cette session'),
              subtitle: const Text(
                'Les réglages par carte ou par position sont prioritaires.',
              ),
              children: [
                for (final field in averageFields.entries)
                  Field(
                    field.value,
                    value: overrides[field.key]?.toString() ?? '',
                    hint: 'Valeur du profil',
                    validation: Validation.number,
                    max: field.value.contains('0–1') ? 1 : double.infinity,
                    onChanged: (v) {
                      final n = parseNumber(v),
                          probability = field.value.contains('0–1');
                      setState(() {
                        if (n != null &&
                            n.isFinite &&
                            n >= 0 &&
                            (!probability || n <= 1)) {
                          overrides[field.key] = n;
                        } else {
                          overrides.remove(field.key);
                        }
                      });
                    },
                  ),
                Slider(
                  value:
                      (overrides['transformed'] ??
                              library.averages.global['transformed'] ??
                              .5)
                          .clamp(0, 1),
                  divisions: 20,
                  label: pct(
                    overrides['transformed'] ??
                        library.averages.global['transformed'] ??
                        .5,
                  ),
                  onChanged: (v) =>
                      setState(() => overrides['transformed'] = v),
                ),
              ],
            ),
          ] else ...[
            const Section('Échantillon et seed'),
            Wrap(
              spacing: 6,
              children: [
                for (final count in ['100', '1000', '10000'])
                  ChoiceChip(
                    label: Text(count),
                    selected: samples == count,
                    onSelected: (_) => update(() => samples = count),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Field(
              'Nombre de combats',
              key: ValueKey(
                'samples-${const ['100', '1000', '10000'].contains(samples) ? samples : 'custom'}',
              ),
              value: samples,
              validation: Validation.number,
              min: 1,
              max: 50000,
              integer: true,
              onChanged: (v) => samples = v,
            ),
            Field(
              'Seed',
              value: seed,
              hint: 'Seed du profil · ${library.raid.seed}',
              validation: Validation.number,
              integer: true,
              max: 2147483647,
              onChanged: (v) => seed = v,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: busy || teams.isEmpty
                      ? null
                      : () => run(library, teams),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Lancer la simulation'),
                ),
                OutlinedButton(
                  onPressed: busy || teams.isEmpty
                      ? null
                      : () => run(library, teams, trace: true),
                  child: const Text('Tracer un combat'),
                ),
                if (lastSeed != null &&
                    completed.any((r) => r.$3.log.isNotEmpty))
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => run(
                            library,
                            teams,
                            trace: true,
                            replay: lastSeed,
                          ),
                    child: Text('Rejouer la seed $lastSeed'),
                  ),
              ],
            ),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
          ],
          if (results.isNotEmpty) ...[
            Section(results.length > 1 ? 'Comparaison' : 'Résultat'),
            const DamageLegend(),
            const SizedBox(height: 10),
          ],
          for (final (i, entry) in results.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Box(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.$1,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Lineup(entry.$2),
                    SynergySummary(entry.$2, library.synergies),
                    const SizedBox(height: 8),
                    if (i > 0) ...[
                      Text(
                        delta(
                          entry.$3.total.damage,
                          results.first.$3.total.damage,
                          'dégâts utiles',
                        ),
                        style: TextStyle(
                          color:
                              entry.$3.total.damage >=
                                  results.first.$3.total.damage
                              ? mint
                              : amber,
                        ),
                      ),
                      if (entry.$3.samples > 0)
                        Text(
                          delta(
                            entry.$3.win * 100,
                            results.first.$3.win * 100,
                            'points de victoire',
                          ),
                          style: const TextStyle(color: muted),
                        ),
                      const SizedBox(height: 8),
                    ],
                    ResultSummary(entry.$3, maximum: maxDamage),
                    const SizedBox(height: 8),
                    Text(
                      explanation(entry.$2, entry.$3),
                      style: const TextStyle(color: muted),
                    ),
                    for (final f in entry.$2)
                      if (entry.$3.cards[f.id] != null)
                        FighterMetrics(f, entry.$3.cards[f.id]!),
                    if (entry.$3.log.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => editor<void>(
                          context,
                          'Journal · seed $lastSeed',
                          BattleLog(entry.$3.log),
                        ),
                        icon: const Icon(Icons.receipt_long),
                        label: const Text('Lire le journal de combat'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String delta(double value, double base, String unit, {int decimals = 1}) {
  final amount = value - base;
  final sign = amount >= 0 ? '+' : '−';
  return '$sign${fmt(amount.abs(), decimals)} $unit${base == 0 ? '' : ' ($sign${pct((amount / base).abs())})'}';
}

String explanation(List<Fighter> cards, Result result) {
  final total = result.total;
  final largest = [...cards]
    ..sort(
      (a, b) => (result.cards[b.id]?.damage ?? 0).compareTo(
        result.cards[a.id]?.damage ?? 0,
      ),
    );
  final support = [...cards]
    ..sort(
      (a, b) => (result.cards[b.id]?.support ?? 0).compareTo(
        result.cards[a.id]?.support ?? 0,
      ),
    );
  final breakdown = [
    ('zone', total.area),
    ('effets négatifs', total.status),
    ('contre-attaques', total.counter),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return [
    if (largest.isNotEmpty && total.damage > 0)
      '${largest.first.name} inflige ${pct(result.cards[largest.first.id]!.damage / total.damage)} des dégâts utiles.',
    if (breakdown.first.$2 > 0)
      'Part des dégâts de ${breakdown.first.$1} · ${pct(breakdown.first.$2 / total.damage)}.',
    if (support.isNotEmpty &&
        (result.cards[support.first.id]?.support ?? 0) > 0)
      '${support.first.name} apporte ${fmt(result.cards[support.first.id]!.support)} dégâts indirects estimés.',
  ].join(' ');
}

class DamageLegend extends StatelessWidget {
  const DamageLegend({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 5,
    children: [
      for (final (i, label) in [
        'Direct',
        'Zone',
        'Effets',
        'Contre-attaques',
      ].indexed)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: StackedBar.colors[i]),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(color: muted)),
          ],
        ),
    ],
  );
}

class ResultSummary extends StatelessWidget {
  const ResultSummary(this.result, {this.maximum, super.key});
  final Result result;
  final double? maximum;
  @override
  Widget build(BuildContext context) {
    final total = result.total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 5,
          children: [
            Text(
              '${fmt(total.damage)} dégâts utiles',
              style: const TextStyle(
                color: mint,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${fmt(result.kills)} ennemis${result.samples == 0 ? ' estimés' : ''}',
            ),
            if (result.samples > 0) ...[
              Text('${fmt(result.waves, 2)} vagues'),
              Text('${pct(result.win)} de victoires'),
            ],
          ],
        ),
        const SizedBox(height: 7),
        StackedBar([
          total.direct,
          total.area,
          total.status,
          total.counter,
        ], maximum: maximum),
        const SizedBox(height: 7),
        Text(
          'Direct ${fmt(total.direct)} · Zone ${fmt(total.area)} · Effets ${fmt(total.status)} · Contres ${fmt(total.counter)}',
          style: const TextStyle(color: muted),
        ),
        Text(
          'Dégâts avant écrêtage ${fmt(total.raw)} · Contribution indirecte ${fmt(total.support)}',
          style: const TextStyle(color: muted),
        ),
        if (result.samples == 0)
          Text(
            '${fmt(result.turns)} tours estimés dans la vague',
            style: const TextStyle(color: muted),
          ),
        if (result.samples > 0) ...[
          Text(
            '${fmt(result.turns)} tours · ${fmt(result.hp)} PV restants · ${result.samples} combats',
            style: const TextStyle(color: muted),
          ),
          Text(
            'Médiane ${fmt(result.median)} · P10 ${fmt(result.p10)} · P90 ${fmt(result.p90)} · Écart-type ${fmt(result.deviation)}',
            style: const TextStyle(color: muted),
          ),
        ],
      ],
    );
  }
}

class FighterMetrics extends StatelessWidget {
  const FighterMetrics(this.fighter, this.metrics, {super.key});
  final Fighter fighter;
  final Metrics metrics;
  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: FighterGlyph(fighter, size: 35),
    title: Text(fighter.name),
    subtitle: Text(
      '${fmt(metrics.damage)} dégâts utiles · ${fmt(metrics.support)} indirects',
    ),
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StackedBar([
              metrics.direct,
              metrics.area,
              metrics.status,
              metrics.counter,
            ]),
            const SizedBox(height: 8),
            Text(
              '${fmt(metrics.attacks)} attaques · ${fmt(metrics.criticals)} critiques · ${fmt(metrics.counters)} contres · ${fmt(metrics.turns)} tours de survie',
            ),
            Text(
              '${fmt(metrics.heals)} soins · ${fmt(metrics.shield)} absorbés · ${fmt(metrics.avoided)} évités · ${fmt(metrics.blocked)} tours adverses empêchés',
            ),
            Text(
              'Transformations ${pct(metrics.transformed)} · Cibles de zone par attaque ${fmt(metrics.attacks == 0 ? 0 : metrics.targets / metrics.attacks)}',
            ),
          ],
        ),
      ),
    ],
  );
}

class BattleLog extends StatefulWidget {
  const BattleLog(this.events, {super.key});
  final List<CombatEvent> events;
  @override
  State<BattleLog> createState() => _BattleLogState();
}

class _BattleLogState extends State<BattleLog> {
  int index = 0;
  @override
  Widget build(BuildContext context) {
    final turns = widget.events.map((e) => e.turn).toSet().toList();
    return PageBody(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: 'Tour précédent',
              onPressed: index == 0 ? null : () => setState(() => index--),
              icon: const Icon(Icons.chevron_left),
            ),
            Text(
              turns[index] == 0 ? 'Début du combat' : 'Tour ${turns[index]}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            IconButton(
              tooltip: 'Tour suivant',
              onPressed: index == turns.length - 1
                  ? null
                  : () => setState(() => index++),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        if (turns.length > 1)
          Slider(
            value: index.toDouble(),
            max: (turns.length - 1).toDouble(),
            divisions: turns.length - 1,
            onChanged: (v) => setState(() => index = v.round()),
          ),
        for (final e in widget.events.where((e) => e.turn == turns[index]))
          ListTile(
            dense: true,
            leading: const Icon(Icons.bolt, size: 18, color: mint),
            title: Text(e.message),
          ),
      ],
    );
  }
}

void _searchIsolate((SendPort, SearchRequest) payload) {
  final (port, input) = payload;
  try {
    port.send(const TeamOptimizationEngine().run(input, port.send));
  } catch (error) {
    port.send(error.toString());
  }
}

class OptimizationScreen extends ConsumerStatefulWidget {
  const OptimizationScreen({super.key});
  @override
  ConsumerState<OptimizationScreen> createState() => _OptimizationScreenState();
}

class _OptimizationScreenState extends ConsumerState<OptimizationScreen> {
  final form = GlobalKey<FormState>();
  final excluded = <String>{}, required = <String>{};
  final locked = <int, String>{};
  final weights = [1.0, 1.0, 1.0, 1.0, 1.0];
  String teamId = '',
      mode = 'all',
      world = '',
      minimum = '0',
      sampleCount = '300';
  int limit = 10;
  bool hybrid = true, running = false;
  Objective objective = Objective.raid;
  SearchProgress progress = const SearchProgress('Préparation', 0);
  SearchResult? result;
  Raid? resultRaid;
  String? resultLocationId;
  Map<String, String> resultItemIds = const {};
  List<Synergy> resultSynergies = [];
  ReceivePort? receiver;
  Isolate? isolate;
  int generation = 0;

  void cancel({bool refresh = true}) {
    generation++;
    receiver?.close();
    receiver = null;
    isolate?.kill(priority: Isolate.immediate);
    isolate = null;
    if (refresh && mounted) setState(() => running = false);
  }

  @override
  void dispose() {
    cancel(refresh: false);
    super.dispose();
  }

  Future<void> start(Library library, Team? team) async {
    if (!form.currentState!.validate()) return;
    final positions = <int, String>{
      if (team != null)
        for (final (i, id) in team.members.indexed)
          if (team.locks.contains(id)) i: id,
      for (final entry in locked.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value,
    };
    final requiredIds = {...required, ...positions.values};
    final original = team?.members.toSet() ?? {};
    final pool = [
      for (final f in library.cards)
        if (!excluded.contains(f.id) &&
            (mode != 'order' || original.contains(f.id)))
          f,
    ];
    final poolIds = pool.map((f) => f.id).toSet();
    if (pool.length < 5 ||
        !requiredIds.every(poolIds.contains) ||
        requiredIds.length > 5 ||
        positions.length != positions.values.toSet().length) {
      toast(
        context,
        'Vérifiez les cartes autorisées, imposées et verrouillées.',
      );
      return;
    }
    final parsedMinimum = parseNumber(minimum);
    if (parsedMinimum == null ||
        !parsedMinimum.isFinite ||
        parsedMinimum < 0 ||
        parsedMinimum > 5 ||
        parsedMinimum != parsedMinimum.roundToDouble()) {
      toast(
        context,
        'Le minimum de cartes d’un univers doit être compris entre 0 et 5.',
      );
      return;
    }
    final minWorld = parsedMinimum.toInt();
    if (minWorld > 0 &&
        (world.isEmpty ||
            pool.where((f) => f.world == world).length < minWorld)) {
      toast(
        context,
        'Le nombre de cartes disponibles dans cet univers est insuffisant.',
      );
      return;
    }
    final input = SearchRequest(
      library.combatLineup(
        pool,
        locationId: team?.locationId,
        itemIds: team?.itemIds ?? const {},
      ),
      library.raid,
      library.averages,
      library.synergies,
      locked: positions,
      required: requiredIds,
      world: world,
      minimum: minWorld,
      hybrid: hybrid,
      objective: objective,
      weights: List.of(weights),
      limit: limit,
      samples: (parseNumber(sampleCount) ?? 300).toInt(),
    );
    final request = mode == 'replace' && team != null
        ? input.withFixedOrder(team.members)
        : input;
    final token = ++generation;
    setState(() {
      running = true;
      result = null;
      resultRaid = library.raid;
      resultLocationId = team?.locationId;
      resultItemIds = team?.itemIds ?? const {};
      resultSynergies = library.synergies;
      progress = const SearchProgress('Préparation', 0);
    });
    try {
      if (kIsWeb) {
        final steps = const TeamOptimizationEngine().steps(request).iterator;
        while (mounted && token == generation) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted || token != generation || !steps.moveNext()) break;
          switch (steps.current) {
            case SearchProgress update:
              setState(() => progress = update);
            case SearchResult found:
              setState(() {
                result = found;
                running = false;
              });
          }
        }
        return;
      }
      final port = ReceivePort();
      receiver = port;
      port.listen((message) {
        if (!mounted || token != generation) return;
        if (message is SearchProgress) {
          setState(() => progress = message);
        } else {
          if (message is SearchResult) {
            setState(() => result = message);
          } else {
            toast(context, 'Impossible de terminer la recherche.');
          }
          cancel();
        }
      });
      final worker = await Isolate.spawn(_searchIsolate, (
        port.sendPort,
        request,
      ), onError: port.sendPort);
      if (!mounted || token != generation) {
        worker.kill(priority: Isolate.immediate);
      } else {
        isolate = worker;
      }
    } catch (_) {
      if (mounted && token == generation) {
        cancel();
        toast(context, 'Impossible de lancer la recherche.');
      }
    }
  }

  Future<void> save(Candidate candidate, int rank) async {
    final library = ref.read(libraryProvider);
    final team = await editor<Team>(
      context,
      'Enregistrer la composition',
      TeamEditor(
        library.cards,
        Team(
          newId(),
          'Composition optimisée $rank',
          candidate.team.map((f) => f.id).toList(),
          locationId: library.location(resultLocationId)?.id,
          itemIds: {
            for (final fighter in candidate.team)
              if (library.item(resultItemIds[fighter.id]) case final item?)
                fighter.id: item.id,
          },
        ),
        locations: library.locations,
        items: library.items,
      ),
    );
    if (team == null || !mounted) return;
    final current = ref.read(libraryProvider);
    await ref
        .read(libraryProvider.notifier)
        .save(current.copy(teams: [...current.teams, team]));
    if (mounted) toast(context, 'Composition enregistrée dans Équipes');
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final worlds = library.cards.map((f) => f.world).toSet();
    final team = library.teams.where((t) => t.id == teamId).firstOrNull;
    final ranking = result?.ranking ?? [];
    final maxDamage = ranking.fold(
      0.0,
      (m, c) => max(m, c.result.total.damage),
    );
    return Form(
      key: form,
      child: PageBody(
        children: [
          Heading(
            'Optimisation',
            'Recherchez les cinq cartes et l’ordre les plus adaptés au raid.',
            action: OutlinedButton.icon(
              onPressed: running ? null : () => context.push('/settings'),
              icon: const Icon(Icons.tune),
              label: const Text('Réglages du raid'),
            ),
          ),
          Choice<Objective>(
            'Objectif',
            objective,
            {for (final o in Objective.values) o: o.label},
            running ? (_) {} : (v) => setState(() => objective = v!),
          ),
          if (objective == Objective.custom)
            for (final (i, label) in [
              'Dégâts / 1 000',
              'Ennemis éliminés',
              'Vagues terminées',
              'Taux de victoire',
              'Pénalité de variabilité / 1 000',
            ].indexed)
              Field(
                'Poids · $label',
                value: weights[i].toString(),
                validation: Validation.number,
                onChanged: (v) => weights[i] = parseNumber(v) ?? 0,
              ),
          Choice(
            'Équipe de référence',
            teamId,
            {'': 'Aucune', for (final t in library.teams) t.id: t.name},
            (v) => setState(() {
              teamId = v ?? '';
              if (teamId.isEmpty) mode = 'all';
            }),
          ),
          if (team != null)
            Choice('Type de recherche', mode, {
              'all': 'Composition et placement',
              'order': 'Placement uniquement',
              'replace': 'Remplacements uniquement',
            }, (v) => setState(() => mode = v!)),
          if (team != null) Lineup(library.resolve(team), locks: team.locks),
          SwitchListTile(
            title: const Text('Validation Monte-Carlo'),
            subtitle: Text(
              hybrid
                  ? 'Les finalistes théoriques sont simulés sur plusieurs échantillons.'
                  : 'Classement sur les estimations d’une vague.',
            ),
            value: hybrid,
            onChanged: running ? null : (v) => setState(() => hybrid = v),
          ),
          if (hybrid)
            Field(
              'Combats par finaliste',
              value: sampleCount,
              validation: Validation.number,
              min: 100,
              max: 10000,
              integer: true,
              onChanged: (v) => sampleCount = v,
            ),
          Choice('Nombre de résultats', limit, {
            10: '10 compositions',
            20: '20 compositions',
          }, (v) => setState(() => limit = v!)),
          ExpansionTile(
            title: Text(
              'Cartes autorisées · ${library.cards.where((f) => !excluded.contains(f.id)).length}/${library.cards.length}',
            ),
            children: [
              for (final f in library.cards)
                CheckboxListTile(
                  title: Text(f.name),
                  subtitle: Text(f.world),
                  value: !excluded.contains(f.id),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      excluded.remove(f.id);
                    } else {
                      excluded.add(f.id);
                      required.remove(f.id);
                      locked.removeWhere((_, id) => id == f.id);
                    }
                  }),
                ),
            ],
          ),
          ExpansionTile(
            title: const Text('Cartes imposées et positions verrouillées'),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final f in library.cards.where(
                    (f) => !excluded.contains(f.id),
                  ))
                    FilterChip(
                      label: Text(f.name),
                      selected: required.contains(f.id),
                      onSelected: (v) => setState(
                        () => v ? required.add(f.id) : required.remove(f.id),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < 5; i++)
                Choice(
                  'Position ${i + 1}',
                  locked[i] ?? '',
                  {
                    '': 'Libre',
                    for (final f in library.cards.where(
                      (f) => !excluded.contains(f.id),
                    ))
                      f.id: f.name,
                  },
                  (v) => setState(() => locked[i] = v ?? ''),
                ),
              Choice('Univers minimum', world, {
                '': 'Aucun',
                for (final w in worlds) w: w,
              }, (v) => setState(() => world = v ?? '')),
              Field(
                'Nombre minimum de cartes de cet univers',
                value: minimum,
                validation: Validation.number,
                max: 5,
                integer: true,
                onChanged: (v) => minimum = v,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (running) ...[
            Text(progress.stage),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress.fraction),
            TextButton(
              onPressed: () => cancel(),
              child: const Text('Annuler la recherche'),
            ),
          ] else
            FilledButton.icon(
              onPressed: library.cards.length < 5
                  ? null
                  : () => start(library, team),
              icon: const Icon(Icons.auto_graph),
              label: const Text('Rechercher les meilleures équipes'),
            ),
          if (result != null) ...[
            const Section('Classement'),
            Text(
              '${result!.evaluated} compositions évaluées · ${result!.global
                  ? 'Recherche exhaustive'
                  : result!.exhaustive
                  ? 'Présélection exhaustive, classement Monte-Carlo approximatif'
                  : 'Recherche approximative'}',
              style: const TextStyle(color: muted),
            ),
            if (result!.hybrid)
              Text(
                'Seed de validation · ${resultRaid!.seed + 1187}',
                style: const TextStyle(color: muted),
              ),
            if (ranking.isEmpty)
              const Box(
                child: Text(
                  'Aucune composition ne satisfait toutes les contraintes.',
                ),
              ),
            if (ranking.isNotEmpty) ...[
              const SizedBox(height: 10),
              const DamageLegend(),
              const SizedBox(height: 10),
            ],
            for (final (i, c) in ranking.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Box(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}. ${c.team.first.name} en tête',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Lineup(c.team),
                      SynergySummary(c.team, resultSynergies),
                      const SizedBox(height: 8),
                      Text(
                        'Score ${fmt(c.score, 2)}${i == 0 ? '' : ' · ${delta(c.score, ranking.first.score, 'vs premier', decimals: 2)}'}',
                        style: const TextStyle(color: purple),
                      ),
                      ResultSummary(c.result, maximum: maxDamage),
                      const SizedBox(height: 8),
                      Text(
                        explanation(c.team, c.result),
                        style: const TextStyle(color: muted),
                      ),
                      TextButton.icon(
                        onPressed: () => save(c, i + 1),
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: const Text('Enregistrer cette équipe'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
