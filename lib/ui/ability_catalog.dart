import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/ability_catalog_store.dart';
import '../domain/ability_catalog.dart';
import '../domain/models.dart';
import 'ability_editor.dart';
import 'common.dart';

Widget abilityForm(Ability? ability) => Consumer(
  builder: (context, ref, _) {
    // Keep the options stable for the lifetime of an open editor.
    final catalog = ref.read(abilityCatalogProvider).snapshot.abilities;
    final type = catalog
        .where((entry) => entry.id == ability?.catalogId)
        .firstOrNull;
    if (ability != null && type == null) return AbilityEditor(ability);
    return _CatalogAbilityEditor(catalog, type ?? catalog.first, ability);
  },
);

class _CatalogAbilityEditor extends StatefulWidget {
  const _CatalogAbilityEditor(this.catalog, this.initialType, this.original);

  final List<CatalogAbility> catalog;
  final CatalogAbility initialType;
  final Ability? original;

  @override
  State<_CatalogAbilityEditor> createState() => _CatalogAbilityEditorState();
}

class _CatalogAbilityEditorState extends State<_CatalogAbilityEditor> {
  final form = GlobalKey<FormState>();
  late CatalogAbility type = widget.initialType;
  late Map<String, String> values = defaults(
    type,
    widget.original?.catalogValues ?? const {},
  );
  late double targetChoice =
      widget.original?.catalogValues['target'] ??
      (widget.original?.effects.any(
                (effect) =>
                    effect.kind == Kind.shield &&
                    effect.target == Target.allies,
              ) ==
              true
          ? 1
          : 0);

  bool get choosesStunTarget =>
      type.id == 'entryStun' &&
      (type.preset?.fields.any((field) => field.key == 'target') ?? false);

  bool get showsTargetChoice => type.id == 'openingShield' || choosesStunTarget;
  bool get showsDurationChoice => type.id == 'attackOnce';

  Map<String, String> defaults(
    CatalogAbility selection, [
    Map<String, double> saved = const {},
  ]) => {
    for (final field in selection.preset?.fields ?? const <AbilityParameter>[])
      field.key:
          (saved[field.key] ?? field.initial)
              ?.toString()
              .replaceFirst(RegExp(r'\.0$'), '')
              .replaceAll('.', ',') ??
          '',
  };

  Map<String, double>? collectedValues() {
    final parameters = type.preset?.fields ?? const <AbilityParameter>[];
    final result = <String, double>{};
    for (final field in parameters) {
      if (showsTargetChoice && field.key == 'target') continue;
      final input = values[field.key]!.trim();
      final value = input.isEmpty ? field.defaultValue : parseNumber(input);
      if (value == null || !field.accepts(value)) return null;
      result[field.key] = value;
    }
    if (showsTargetChoice) result['target'] = targetChoice;
    return result;
  }

  Future<void> openAdvanced() async {
    final parsed = collectedValues();
    final original = type.id == widget.original?.catalogId
        ? widget.original
        : null;
    final draft = parsed == null
        ? original ?? Ability(type.label, Trigger.before, [])
        : type.create(parsed);
    final ability = await editor<Ability>(
      context,
      'Capacité avancée',
      AbilityEditor(draft),
    );
    if (mounted && ability != null) Navigator.pop(context, ability);
  }

  @override
  Widget build(BuildContext context) {
    final preset = type.preset;
    return Form(
      key: form,
      child: PageBody(
        children: [
          SearchableChoice(
            'Type de capacité',
            type,
            {for (final entry in widget.catalog) entry: entry.label},
            (selected) {
              if (selected == type) return;
              setState(() {
                type = selected;
                values = defaults(selected);
                targetChoice = 0;
              });
            },
          ),
          if (!type.hasEffects)
            const Box(
              child: Text(
                'Paramètres à renseigner. La capacité reste inactive dans la simulation jusqu’à l’ajout d’un effet.',
              ),
            ),
          if (preset != null) ...[
            if (showsTargetChoice)
              Choice(
                choosesStunTarget ? 'Cible' : 'Cible du bouclier',
                targetChoice,
                choosesStunTarget
                    ? {0.0: 'Actif adverse', 1.0: 'Toute l’équipe adverse'}
                    : {0.0: 'Uniquement soi', 1.0: 'Toute l’équipe'},
                (selected) => setState(() => targetChoice = selected ?? 0),
              ),
            if (showsDurationChoice)
              Choice(
                'Durée du boost',
                parseNumber(values['duration'] ?? '') ?? 1.0,
                {1.0: 'Tour', 0.0: 'Combat'},
                (selected) => setState(
                  () => values['duration'] = (selected ?? 1).toString(),
                ),
              ),
            if (type.hasEffects &&
                type.id != 'critical' &&
                preset.fields.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Renseigne les valeurs de ta carte.',
                  style: const TextStyle(color: muted),
                ),
              ),
            LayoutBuilder(
              builder: (context, constraints) {
                final fields = [
                  for (final field in preset.fields)
                    if ((!showsTargetChoice || field.key != 'target') &&
                        (!showsDurationChoice || field.key != 'duration'))
                      Field(
                        field.min == 0
                            ? '${field.label} · max ${fmt(field.max)}'
                            : '${field.label} · ${fmt(field.min)} à ${fmt(field.max)}',
                        key: ValueKey((type, field.key)),
                        value: values[field.key]!,
                        hint: field.defaultValue == null
                            ? null
                            : '${fmt(field.defaultValue!)} par défaut',
                        validation: Validation.number,
                        min: field.min,
                        max: field.max,
                        integer: field.integer,
                        onChanged: (value) => values[field.key] = value,
                      ),
                ];
                if (constraints.maxWidth < 570 || fields.length < 2) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: fields,
                  );
                }
                return Wrap(
                  spacing: 12,
                  children: [
                    for (final field in fields)
                      SizedBox(
                        width: (constraints.maxWidth - 12) / 2,
                        child: field,
                      ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              final parsed = collectedValues();
              if (parsed != null) Navigator.pop(context, type.create(parsed));
            },
            child: Text(
              type.hasEffects
                  ? 'Enregistrer la capacité'
                  : 'Ajouter à la fiche',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: openAdvanced,
            child: const Text('Configuration avancée'),
          ),
        ],
      ),
    );
  }
}
