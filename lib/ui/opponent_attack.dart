import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/recommendation.dart';
import 'common.dart';

final opponentAttackMultiplierProvider = StateProvider<double?>((ref) => null);

class OpponentAttackButton extends ConsumerWidget {
  const OpponentAttackButton(this.fixedAttack, {super.key});

  final double? fixedAttack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(opponentAttackMultiplierProvider);
    final multiplier = selection ?? OwnedTeamOptimizer.enemyAttackMultiplier;
    final label = selection == null && fixedAttack != null
        ? '${fmt(fixedAttack!)} (profil)'
        : pct(multiplier);
    return OutlinedButton.icon(
      icon: const Icon(Icons.tune_rounded),
      label: Text('ATK adverse · $label'),
      onPressed: () async {
        final form = GlobalKey<FormState>();
        var input = fmt(multiplier * 100, 2);
        final result = await showDialog<(double?,)>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('ATK adverse'),
            scrollable: true,
            content: Form(
              key: form,
              child: Field(
                'Pourcentage de l’ATK moyenne',
                value: input,
                validation: Validation.number,
                onChanged: (value) => input = value,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, (null,)),
                child: const Text('Réinitialiser'),
              ),
              FilledButton(
                onPressed: () {
                  if (!form.currentState!.validate()) return;
                  Navigator.pop(context, (parseNumber(input)! / 100,));
                },
                child: const Text('Appliquer'),
              ),
            ],
          ),
        );
        if (!context.mounted || result == null) return;
        ref.read(opponentAttackMultiplierProvider.notifier).state = result.$1;
      },
    );
  }
}
