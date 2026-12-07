import 'package:flutter/material.dart';

import '../domain/models.dart';
import 'common.dart';

class AbilityEditor extends StatefulWidget {
  const AbilityEditor(this.ability, {super.key});
  final Ability? ability;
  @override
  State<AbilityEditor> createState() => _AbilityEditorState();
}

class _AbilityEditorState extends State<AbilityEditor> {
  final form = GlobalKey<FormState>();
  late String name, chance, limit, threshold;
  late Trigger trigger;
  late Presence presence;
  late bool transformed;
  late List<Effect> effects;
  @override
  void initState() {
    super.initState();
    final a = widget.ability;
    name = a?.name ?? '';
    chance = (a?.chance ?? 1).toString();
    limit = (a?.limit ?? 0).toString();
    threshold = (a?.threshold ?? .35).toString();
    trigger = a?.trigger ?? Trigger.before;
    presence = a?.presence ?? Presence.field;
    transformed = a?.transformed ?? false;
    effects = [...?a?.effects];
  }

  Future<void> effect([int? index]) async {
    final edited = await editor<Effect>(
      context,
      'Effet',
      EffectEditor(index == null ? null : effects[index]),
    );
    if (edited == null || !mounted) return;
    setState(() {
      if (index == null) {
        effects.add(edited);
      } else {
        effects[index] = edited;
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
        Choice('Déclencheur', trigger, {
          for (final t in Trigger.values) t: t.label,
        }, (v) => setState(() => trigger = v!)),
        Choice('Présence', presence, {
          for (final p in Presence.values) p: p.label,
        }, (v) => setState(() => presence = v!)),
        Field(
          'Probabilité (0–1)',
          value: chance,
          validation: Validation.number,
          max: 1,
          onChanged: (v) => chance = v,
        ),
        Field(
          'Activations max (0 = illimité)',
          value: limit,
          validation: Validation.number,
          integer: true,
          onChanged: (v) => limit = v,
        ),
        if (trigger.atHealthThreshold || trigger == Trigger.lowHealth)
          Field(
            'Seuil des PV (0–1)',
            value: threshold,
            validation: Validation.number,
            max: 1,
            onChanged: (v) => threshold = v,
          ),
        SwitchListTile(
          title: const Text('Uniquement après transformation'),
          value: transformed,
          onChanged: (v) => setState(() => transformed = v),
        ),
        const Section('Effets'),
        for (var i = 0; i < effects.length; i++)
          Card(
            child: ListTile(
              title: Text(effects[i].description),
              onTap: () => effect(i),
              trailing: IconButton(
                tooltip: 'Retirer l’effet',
                onPressed: () => setState(() => effects.removeAt(i)),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        TextButton.icon(
          onPressed: effect,
          icon: const Icon(Icons.add),
          label: const Text('Ajouter un effet'),
        ),
        FilledButton(
          onPressed: effects.isEmpty
              ? null
              : () {
                  if (!form.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    Ability(
                      name.trim(),
                      trigger,
                      effects,
                      chance: parseNumber(chance)!,
                      limit: parseNumber(limit)!.toInt(),
                      threshold: parseNumber(threshold) ?? .35,
                      presence: presence,
                      transformed: transformed,
                      requiresWorldAlly:
                          widget.ability?.requiresWorldAlly ?? false,
                    ),
                  );
                },
          child: const Text('Enregistrer la capacité'),
        ),
      ],
    ),
  );
}

class EffectEditor extends StatefulWidget {
  const EffectEditor(this.effect, {super.key});
  final Effect? effect;
  @override
  State<EffectEditor> createState() => _EffectEditorState();
}

class _EffectEditorState extends State<EffectEditor> {
  final form = GlobalKey<FormState>();
  late Kind kind;
  late Target target;
  late Basis basis;
  late StackRule rule;
  late String value, chance, turns, stacks, attackReduction, hitPower;
  late bool persistent;
  late String calculation;
  late Set<Kind> cleanses;
  @override
  void initState() {
    super.initState();
    final e = widget.effect;
    kind = e?.kind ?? Kind.critical;
    cleanses = {
      ...(e?.cleanses ?? const {Kind.burn, Kind.poison, Kind.freeze}),
    };
    target = e?.target ?? Target.self;
    basis = e?.basis ?? Basis.fixed;
    rule = e?.rule ?? StackRule.refresh;
    value = (e?.value ?? 1.5).toString();
    hitPower = kind == Kind.multiHit ? (e!.value * 100).toString() : '';
    chance = (e?.chance ?? 1).toString();
    turns = (e?.turns ?? 0).toString();
    stacks = (e?.stacks ?? 1).toString();
    final reduction = kind == Kind.attackDown
        ? e!.value
        : e?.attackReduction ?? 0;
    attackReduction = reduction == 0 && kind != Kind.attackDown
        ? ''
        : (reduction * 100).toString().replaceAll('.', ',');
    persistent = e?.persistent ?? false;
    calculation = e?.multiplicative?.toString() ?? 'default';
  }

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: PageBody(
      children: [
        SearchableChoice(
          'Type',
          kind,
          {for (final k in Kind.values) k: k.label},
          (v) => setState(() {
            kind = v;
            if (kind == Kind.attackDown &&
                widget.effect == null &&
                target == Target.self) {
              target = Target.enemy;
            }
          }),
        ),
        Choice('Cible', target, {
          for (final t in Target.values) t: t.label,
        }, (v) => setState(() => target = v!)),
        if ({Kind.heal, Kind.shield, Kind.poison}.contains(kind))
          Choice('Base de calcul', basis, {
            for (final b in Basis.values) b: b.label,
          }, (v) => setState(() => basis = v!)),
        if (!{
          Kind.dodge,
          Kind.freeze,
          Kind.cleanse,
          Kind.transform,
          Kind.attackDown,
          Kind.multiHit,
        }.contains(kind))
          Field(
            kind == Kind.critical || kind == Kind.counter
                ? 'Multiplicateur'
                : kind == Kind.lifeSteal
                ? 'Part des dégâts infligés (0,175 pour 17,5 %)'
                : basis == Basis.fixed &&
                      {Kind.heal, Kind.shield, Kind.poison}.contains(kind)
                ? 'Valeur fixe'
                : 'Coefficient (0,15 pour 15 %)',
            value: value,
            validation: Validation.number,
            max: kind == Kind.lifeSteal ? 1 : double.infinity,
            onChanged: (v) => value = v,
          ),
        if (kind == Kind.multiHit)
          Field(
            'ATK par coup (%)',
            key: const ValueKey(Kind.multiHit),
            value: hitPower,
            validation: Validation.number,
            max: 100,
            onChanged: (v) => hitPower = v,
          ),
        if (kind == Kind.burn || kind == Kind.attackDown)
          Field(
            'Réduction d’ATK (%)',
            key: ValueKey(kind),
            value: attackReduction,
            hint: kind == Kind.burn ? '0 par défaut' : null,
            validation: Validation.number,
            max: 100,
            onChanged: (v) => attackReduction = v,
          ),
        if (kind == Kind.cleanse)
          Wrap(
            spacing: 8,
            children: [
              for (final status in [
                Kind.burn,
                Kind.poison,
                Kind.freeze,
                Kind.attackDown,
              ])
                FilterChip(
                  label: Text(status.label),
                  selected: cleanses.contains(status),
                  onSelected: (enabled) => setState(() {
                    if (enabled) {
                      cleanses.add(status);
                    } else {
                      cleanses.remove(status);
                    }
                  }),
                ),
            ],
          ),
        Field(
          'Probabilité (0–1)',
          value: chance,
          validation: Validation.number,
          max: 1,
          onChanged: (v) => chance = v,
        ),
        Field(
          'Durée (0 = permanent)',
          value: turns,
          validation: Validation.number,
          min: {Kind.burn, Kind.poison, Kind.freeze}.contains(kind) ? 1 : 0,
          integer: true,
          onChanged: (v) => turns = v,
        ),
        Choice('Règle de cumul', rule, {
          for (final r in StackRule.values) r: r.label,
        }, (v) => setState(() => rule = v!)),
        Field(
          kind == Kind.multiHit ? 'Nombre de coups' : 'Cumuls max',
          value: stacks,
          validation: Validation.number,
          min: kind == Kind.multiHit ? 2 : 1,
          max: kind == Kind.multiHit ? 5 : double.infinity,
          integer: true,
          onChanged: (v) => stacks = v,
        ),
        if (kind == Kind.attack || kind == Kind.growth)
          Choice('Calcul du bonus', calculation, {
            'default': 'Règle du raid',
            'true': 'Multiplicatif',
            'false': 'Additif',
          }, (v) => setState(() => calculation = v!)),
        SwitchListTile(
          title: const Text('Persiste après la mort du lanceur'),
          value: persistent,
          onChanged: (v) => setState(() => persistent = v),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            final reduction = (parseNumber(attackReduction) ?? 0) / 100;
            Navigator.pop(
              context,
              Effect(
                kind,
                target: target,
                basis: basis,
                rule: rule,
                value: switch (kind) {
                  Kind.attackDown => reduction,
                  Kind.multiHit => parseNumber(hitPower)! / 100,
                  _ => parseNumber(value) ?? 0,
                },
                chance: parseNumber(chance)!,
                turns: parseNumber(turns)!.toInt(),
                stacks: parseNumber(stacks)!.toInt(),
                persistent: persistent,
                cleanses: cleanses,
                attackReduction: kind == Kind.burn ? reduction : 0,
                multiplicative: calculation == 'default'
                    ? null
                    : calculation == 'true',
              ),
            );
          },
          child: const Text('Enregistrer l’effet'),
        ),
      ],
    ),
  );
}
