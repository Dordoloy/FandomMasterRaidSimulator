import '../domain/ability_catalog.dart';
import '../domain/models.dart';

const _abilityHeaders = [
  'Capacité',
  'Nom',
  'Déclencheur',
  'Présence',
  'Probabilité',
  'Seuil PV',
  'Limite',
  'Transformé',
  'Allié même univers',
];
const _fieldHeaders = [
  'Capacité du champ',
  'Clé',
  'Libellé',
  'Minimum',
  'Maximum',
  'Valeur initiale',
  'Valeur par défaut',
  'Entier',
];
const _effectHeaders = [
  'Capacité de l’effet',
  'Effet',
  'Cible',
  'Base',
  'Valeur',
  'Chance de l’effet',
  'Tours',
  'Cumuls',
  'Règle de cumul',
  'Persistant',
  'Multiplicatif',
  'Purifie',
  'Réduction ATK',
];
const _lifeStealColumn = 'Vol de vie (%)';
const _initiativeColumn = 'Initiative';
const _pierceColumn = 'Percée (%)';
const _copyColumn = 'Copie adverse';
const _rageColumn = 'Rage (%)';
const _teamGuardColumn = 'Protection après perte (%)';
const _silenceColumn = 'Silence';
const _strongHitColumn = 'Première frappe (%)';
const _reflectColumn = 'Renvoi de dégâts (%)';
const _attackOnceColumn = 'Boost d’attaque une fois (%)';

List<CatalogAbility> parseAbilitySheet(String csv) {
  final rows = _readCsv(csv);
  if (rows.isEmpty) throw const FormatException('Le catalogue est vide.');

  final abilities = _table(rows, _abilityHeaders);
  final fields = _table(rows, _fieldHeaders);
  final effects = _table(rows, [
    ..._effectHeaders,
    if (rows.first.contains(_lifeStealColumn)) _lifeStealColumn,
    if (rows.first.contains(_initiativeColumn)) _initiativeColumn,
    if (rows.first.contains(_pierceColumn)) _pierceColumn,
    if (rows.first.contains(_copyColumn)) _copyColumn,
    if (rows.first.contains(_rageColumn)) _rageColumn,
    if (rows.first.contains(_teamGuardColumn)) _teamGuardColumn,
    if (rows.first.contains(_silenceColumn)) _silenceColumn,
    if (rows.first.contains(_strongHitColumn)) _strongHitColumn,
    if (rows.first.contains(_reflectColumn)) _reflectColumn,
    if (rows.first.contains(_attackOnceColumn)) _attackOnceColumn,
  ]);
  if (abilities.isEmpty) throw const FormatException('Le catalogue est vide.');

  final ids = <String>{};
  for (final row in abilities) {
    final id = row.key;
    if (!_identifier.hasMatch(id) || !ids.add(id)) {
      row.fail(_abilityHeaders.first, 'identifiant invalide ou en double');
    }
  }
  for (final row in [...fields, ...effects]) {
    if (!ids.contains(row.key)) {
      row.fail(row.cells.keys.first, 'capacité inconnue « ${row.key} »');
    }
  }

  final parameters = <String, Map<String, AbilityParameter>>{};
  for (final row in fields) {
    final byKey = parameters.putIfAbsent(row.key, () => {});
    final key = row['Clé'];
    if (!_identifier.hasMatch(key) || byKey.containsKey(key)) {
      row.fail('Clé', 'identifiant de champ invalide ou en double');
    }
    final field = AbilityParameter(
      key,
      row.required('Libellé'),
      min: row.number('Minimum') ?? 0,
      max: row.number('Maximum') ?? 100,
      initial: row.number('Valeur initiale'),
      defaultValue: row.number('Valeur par défaut'),
      integer: row.flag('Entier') ?? false,
    );
    if (field.min > field.max ||
        (field.integer && field.min.ceil() > field.max.floor())) {
      row.fail('Maximum', 'intervalle vide');
    }
    for (final (column, value) in [
      ('Valeur initiale', field.initial),
      ('Valeur par défaut', field.defaultValue),
    ]) {
      if (value != null && !field.accepts(value)) {
        row.fail(column, 'valeur hors limites');
      }
    }
    byKey[key] = field;
  }

  final effectBuilders = <String, List<Effect Function(Map<String, double>)>>{};
  for (final row in effects) {
    effectBuilders
        .putIfAbsent(row.key, () => [])
        .add(_buildEffect(row, parameters[row.key] ?? const {}));
  }

  return List.unmodifiable(
    abilities.map((row) {
      final id = row.key;
      final label = row.required('Nom');
      final fields = parameters[id] ?? const <String, AbilityParameter>{};
      final effects = effectBuilders[id] ?? const [];
      final trigger = row.choice(
        'Déclencheur',
        Trigger.values,
        fallback: effects.isEmpty ? Trigger.before : null,
      );
      final presence = row.choice(
        'Présence',
        Presence.values,
        fallback: Presence.field,
      );
      final chance = row.value('Probabilité', fields, 1, max: 1);
      final threshold = row.value('Seuil PV', fields, .35, max: 1);
      final limit = row.value('Limite', fields, 0, whole: true, max: 5000);
      final transformed = row.flag('Transformé') ?? false;
      final requiresAlly = row.flag('Allié même univers') ?? false;
      return CatalogAbility(
        id,
        label,
        effects.isEmpty && fields.isEmpty
            ? null
            : AbilityPreset(
                fields.values.toList(growable: false),
                (values) => Ability(
                  label,
                  trigger,
                  [for (final effect in effects) effect(values)],
                  presence: presence,
                  chance: chance(values),
                  threshold: threshold(values),
                  limit: limit(values).toInt(),
                  transformed: transformed,
                  requiresWorldAlly: requiresAlly,
                ),
              ),
        hasEffects: effects.isNotEmpty,
      );
    }),
  );
}

Effect Function(Map<String, double>) _buildEffect(
  _SheetRow row,
  Map<String, AbilityParameter> fields,
) {
  // The shared sheet keeps a zero-value heal in the legacy columns so that
  // older APKs can still sync the rest of the catalog.
  final hasLifeSteal = row.cells[_lifeStealColumn]?.isNotEmpty ?? false;
  final hasInitiative = row.cells[_initiativeColumn]?.isNotEmpty ?? false;
  final hasPierce = row.cells[_pierceColumn]?.isNotEmpty ?? false;
  final hasCopy = row.cells[_copyColumn]?.isNotEmpty ?? false;
  final hasRage = row.cells[_rageColumn]?.isNotEmpty ?? false;
  final hasTeamGuard = row.cells[_teamGuardColumn]?.isNotEmpty ?? false;
  final hasSilence = row.cells[_silenceColumn]?.isNotEmpty ?? false;
  final hasStrongHit = row.cells[_strongHitColumn]?.isNotEmpty ?? false;
  final hasReflect = row.cells[_reflectColumn]?.isNotEmpty ?? false;
  final hasAttackOnce = row.cells[_attackOnceColumn]?.isNotEmpty ?? false;
  final kind = hasAttackOnce
      ? Kind.attackOnce
      : hasReflect
      ? Kind.reflect
      : hasSilence
      ? Kind.silence
      : hasStrongHit
      ? Kind.strongHit
      : hasInitiative
      ? Kind.initiative
      : hasLifeSteal
      ? Kind.lifeSteal
      : hasPierce
      ? Kind.pierce
      : hasCopy
      ? Kind.copyOpponent
      : hasRage
      ? Kind.rage
      : hasTeamGuard
      ? Kind.teamGuardAfterLoss
      : row.choice('Effet', Kind.values);
  final target = row.choice('Cible', Target.values, fallback: Target.self);
  final basis = row.choice('Base', Basis.values, fallback: Basis.fixed);
  final rule = row.choice(
    'Règle de cumul',
    StackRule.values,
    fallback: StackRule.refresh,
  );
  final value = row.value(
    hasAttackOnce
        ? _attackOnceColumn
        : hasReflect
        ? _reflectColumn
        : hasStrongHit
        ? _strongHitColumn
        : hasLifeSteal
        ? _lifeStealColumn
        : hasPierce
        ? _pierceColumn
        : hasRage
        ? _rageColumn
        : hasTeamGuard
        ? _teamGuardColumn
        : 'Valeur',
    fields,
    0,
    max: kind == Kind.lifeSteal ? 1 : 1000000,
  );
  final chance = row.value('Chance de l’effet', fields, 1, max: 1);
  final turns = row.value('Tours', fields, 0, whole: true, max: 5000);
  final stacks = row.value('Cumuls', fields, 1, whole: true, min: 1, max: 5000);
  final reduction = row.value('Réduction ATK', fields, 0, max: 1);
  final persistent = row.flag('Persistant') ?? false;
  final multiplicative = row.flag('Multiplicatif');
  final cleanses = row['Purifie'];
  final statuses = cleanses.isEmpty
      ? const {Kind.burn, Kind.poison, Kind.freeze}
      : cleanses == '-'
      ? const <Kind>{}
      : Set<Kind>.unmodifiable(
          cleanses.split('|').map((name) {
            return Kind.values.asNameMap()[name.trim()] ??
                row.fail('Purifie', 'effet inconnu « $name »');
          }),
        );
  return (values) => Effect(
    kind,
    target: target,
    basis: basis,
    rule: rule,
    value: value(values),
    chance: chance(values),
    turns: turns(values).toInt(),
    stacks: stacks(values).toInt(),
    attackReduction: reduction(values),
    persistent: persistent,
    multiplicative: multiplicative,
    cleanses: statuses,
  );
}

final _identifier = RegExp(r'^[a-zA-Z][a-zA-Z0-9_-]*$');

class _SheetRow {
  _SheetRow(this.line, this.cells);
  final int line;
  final Map<String, String> cells;

  String get key => cells.values.first;
  String operator [](String column) => cells[column]!;
  Never fail(String column, String reason) =>
      throw FormatException('Ligne $line, $column · $reason.');

  String required(String column) {
    final text = this[column];
    return text.isEmpty ? fail(column, 'valeur manquante') : text;
  }

  double? number(String column) {
    final text = this[column];
    if (text.isEmpty) return null;
    final percent = text.endsWith('%');
    final raw = percent ? text.substring(0, text.length - 1).trim() : text;
    final number = double.tryParse(raw.replaceAll(',', '.'));
    if (number == null || !number.isFinite || number.abs() > 1000000) {
      fail(column, 'nombre invalide « $text »');
    }
    return percent ? number / 100 : number;
  }

  bool? flag(String column) => switch (this[column].toLowerCase()) {
    '' => null,
    'true' || 'vrai' || 'oui' || '1' => true,
    'false' || 'faux' || 'non' || '0' => false,
    _ => fail(column, 'utilise oui ou non'),
  };

  T choice<T extends Enum>(String column, List<T> values, {T? fallback}) {
    final text = this[column];
    if (text.isEmpty && fallback != null) return fallback;
    return values.asNameMap()[text] ?? fail(column, 'code inconnu « $text »');
  }

  double Function(Map<String, double>) value(
    String column,
    Map<String, AbilityParameter> fields,
    double fallback, {
    double min = 0,
    double max = 1000000,
    bool whole = false,
  }) {
    final text = this[column];
    if (text.startsWith(r'$')) {
      final percent = text.endsWith('%');
      final key = text.substring(1, percent ? text.length - 1 : text.length);
      final field = fields[key] ?? fail(column, 'champ inconnu « $key »');
      final scale = percent ? 100 : 1;
      final low = field.integer ? field.min.ceil() : field.min;
      final high = field.integer ? field.max.floor() : field.max;
      if (low / scale < min ||
          high / scale > max ||
          (whole && (!field.integer || percent))) {
        fail(column, 'les limites du champ « $key » sont incompatibles');
      }
      return (values) => values[key]! / scale;
    }
    final constant = number(column) ?? fallback;
    if (constant < min ||
        constant > max ||
        (whole && constant != constant.truncateToDouble())) {
      fail(column, 'valeur hors limites');
    }
    return (_) => constant;
  }
}

List<_SheetRow> _table(List<List<String>> rows, List<String> columns) {
  final indices = [for (final name in columns) rows.first.indexOf(name)];
  for (var i = 0; i < columns.length; i++) {
    if (indices[i] < 0 || rows.first.lastIndexOf(columns[i]) != indices[i]) {
      throw FormatException('En-tête absent ou en double · ${columns[i]}.');
    }
  }
  final result = <_SheetRow>[];
  for (var i = 1; i < rows.length; i++) {
    final row = rows[i];
    final cells = {
      for (var j = 0; j < columns.length; j++)
        columns[j]: indices[j] < row.length ? row[indices[j]] : '',
    };
    if (cells.values.every((value) => value.isEmpty)) continue;
    final entry = _SheetRow(i + 1, cells);
    entry.required(columns.first);
    result.add(entry);
  }
  return result;
}

final _csvCell = RegExp(r'"((?:[^"]|"")*)"|([^",\r\n]*)');

List<List<String>> _readCsv(String csv) {
  final rows = <List<String>>[];
  var row = <String>[];
  var offset = csv.startsWith('\uFEFF') ? 1 : 0;
  while (offset < csv.length) {
    final cell = _csvCell.matchAsPrefix(csv, offset)!;
    row.add((cell[1]?.replaceAll('""', '"') ?? cell[2]!).trim());
    offset = cell.end;
    if (offset == csv.length) break;
    final separator = csv[offset++];
    if (separator == ',') continue;
    if (separator != '\r' && separator != '\n') {
      throw FormatException('CSV invalide à la ligne ${rows.length + 1}.');
    }
    if (separator == '\r' && offset < csv.length && csv[offset] == '\n') {
      offset++;
    }
    rows.add(row);
    row = [];
  }
  if (row.isNotEmpty) rows.add(row);
  return rows;
}
