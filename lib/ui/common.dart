import 'dart:convert';
import 'package:flutter/material.dart';
import '../domain/models.dart';

const mint = Color(0xff70edbf);
const ink = Color(0xff0c111b);
const panel = Color(0xff151e2b);
const muted = Color(0xffa7b3c6);
const line = Color(0xff2c394b);
const purple = Color(0xffbca3ff);
const amber = Color(0xffffb877);

final raidTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  colorScheme: const ColorScheme.dark(
    primary: mint,
    onPrimary: ink,
    secondary: purple,
    surface: panel,
    onSurface: Color(0xfff0f4ff),
    outline: line,
    error: Color(0xffffa9a7),
  ),
  scaffoldBackgroundColor: ink,
  appBarTheme: const AppBarTheme(
    backgroundColor: ink,
    surfaceTintColor: Colors.transparent,
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: panel,
    indicatorColor: Color(0xff21443c),
  ),
  cardTheme: CardThemeData(
    color: panel,
    margin: EdgeInsets.zero,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: line),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: panel,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: line),
    ),
  ),
);

class PageBody extends StatelessWidget {
  const PageBody({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.title, this.subtitle, {this.action, super.key});
  final String title, subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -.8,
          ),
        ),
        const SizedBox(height: 6),
        Text(subtitle, style: const TextStyle(color: muted)),
        if (action != null) ...[const SizedBox(height: 14), action!],
      ],
    ),
  );
}

class Box extends StatelessWidget {
  const Box({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 10),
    child: Text(
      title,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
    ),
  );
}

class Choice<T> extends StatelessWidget {
  const Choice(
    this.label,
    this.value,
    this.options,
    this.onChanged, {
    super.key,
  });
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: options.containsKey(value) ? value : null,
          items: [
            for (final e in options.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    ),
  );
}

class SearchableChoice<T> extends StatefulWidget {
  const SearchableChoice(
    this.label,
    this.value,
    this.options,
    this.onChanged, {
    super.key,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  State<SearchableChoice<T>> createState() => _SearchableChoiceState<T>();
}

class _SearchableChoiceState<T> extends State<SearchableChoice<T>> {
  late T selected = widget.value;
  final text = TextEditingController();
  late final focus = FocusNode()..addListener(updateText);

  void updateText() {
    if (focus.hasFocus) {
      text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: text.text.length,
      );
    } else {
      text.text = widget.options[selected] ?? '';
    }
  }

  @override
  void didUpdateWidget(SearchableChoice<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    selected = widget.value;
  }

  @override
  void dispose() {
    focus.dispose();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DropdownMenu<T>(
      label: Text(widget.label),
      leadingIcon: const Icon(Icons.search),
      expandedInsets: EdgeInsets.zero,
      menuHeight: 300,
      maxLines: null,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.search,
      controller: text,
      focusNode: focus,
      initialSelection: widget.value,
      enableFilter: true,
      filterCallback: (entries, input) {
        final query = searchableText(input);
        return entries
            .where((entry) => searchableText(entry.label).contains(query))
            .toList();
      },
      searchCallback: (entries, input) {
        final query = searchableText(input);
        if (query.isEmpty) return null;
        final index = entries.indexWhere(
          (entry) => searchableText(entry.label).contains(query),
        );
        return index < 0 ? null : index;
      },
      dropdownMenuEntries: [
        for (final option in widget.options.entries)
          DropdownMenuEntry(value: option.key, label: option.value),
      ],
      onSelected: (value) {
        if (value != null) {
          selected = value;
          widget.onChanged(value);
        }
        text.text = widget.options[selected] ?? '';
        focus.unfocus();
      },
    ),
  );
}

String searchableText(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp('[àâä]'), 'a')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[îï]'), 'i')
    .replaceAll(RegExp('[ôö]'), 'o')
    .replaceAll(RegExp('[ùûü]'), 'u');

class LoadoutChoice extends StatelessWidget {
  const LoadoutChoice(
    this.label,
    this.emptyLabel,
    this.selected,
    this.entries,
    this.onChanged, {
    super.key,
  });

  final String label, emptyLabel;
  final String? selected;
  final List<LoadoutBonus> entries;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Choice(
    label,
    entries.any((entry) => entry.id == selected) ? selected! : '',
    {'': emptyLabel, for (final entry in entries) entry.id: entry.name},
    (value) => onChanged(value == '' ? null : value),
  );
}

class EquippedItemLabel extends StatelessWidget {
  const EquippedItemLabel(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.backpack_outlined, size: 14, color: mint),
      const SizedBox(width: 5),
      Flexible(
        child: Text(name, style: const TextStyle(color: mint, fontSize: 12)),
      ),
    ],
  );
}

enum Validation { optional, text, number }

class Field extends StatelessWidget {
  const Field(
    this.label, {
    this.value = '',
    this.onChanged,
    this.validation = Validation.optional,
    this.hint,
    this.controller,
    this.focusNode,
    this.onFieldSubmitted,
    this.suffixIcon,
    this.integer = false,
    this.min = 0,
    this.max = double.infinity,
    super.key,
  });
  final String label, value;
  final String? hint;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final Widget? suffixIcon;
  final ValueChanged<String>? onChanged, onFieldSubmitted;
  final Validation validation;
  final bool integer;
  final num min, max;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      initialValue: controller == null ? value : null,
      controller: controller,
      focusNode: focusNode,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: suffixIcon,
      ),
      keyboardType: validation == Validation.number
          ? TextInputType.numberWithOptions(decimal: !integer, signed: min < 0)
          : null,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      validator: (text) {
        final input = text?.trim() ?? '';
        if (validation == Validation.text && input.isEmpty) {
          return 'Champ requis';
        }
        if (validation == Validation.number) {
          if (input.isEmpty && hint != null) return null;
          final number = parseNumber(input);
          if (number == null ||
              !number.isFinite ||
              number < min ||
              number > max ||
              (integer && number != number.roundToDouble())) {
            return 'Valeur ${max.isFinite ? 'entre $min et $max' : '≥ $min'}';
          }
        }
        return null;
      },
    ),
  );
}

double? parseNumber(String input) =>
    double.tryParse(input.trim().replaceAll(',', '.'));
String fmt(num value, [int places = 1]) => value
    .toStringAsFixed(places)
    .replaceFirst(RegExp(r'\.0+$'), '')
    .replaceAll('.', ',');
String pct(num value) => '${fmt(value * 100)} %';
void toast(BuildContext context, String message) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(message)));

Future<T?> editor<T>(BuildContext context, String title, Widget content) =>
    Navigator.of(context).push<T>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(child: content),
        ),
      ),
    );

Future<bool> confirm(
  BuildContext context,
  String title,
  String description,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    ) ??
    false;

class FighterGlyph extends StatelessWidget {
  const FighterGlyph(this.fighter, {this.size = 48, super.key});
  final Fighter fighter;
  final double size;
  @override
  Widget build(BuildContext context) {
    final color = fighter.world.toLowerCase() == 'bleach' ? purple : amber;
    final data = fighter.art;
    if (data.isNotEmpty) {
      try {
        final bytes = base64Decode(data);
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _glyph(color),
          ),
        );
      } on FormatException {
        return _glyph(color);
      }
    }
    return _glyph(color);
  }

  Widget _glyph(Color color) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      gradient: LinearGradient(
        colors: [color.withValues(alpha: .28), color.withValues(alpha: .06)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      border: Border.all(color: color.withValues(alpha: .24)),
    ),
    child: Text(
      fighter.name.isEmpty ? '?' : fighter.name.characters.first.toUpperCase(),
      style: TextStyle(
        fontSize: size * .43,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    ),
  );
}

class StackedBar extends StatelessWidget {
  const StackedBar(this.values, {this.maximum, super.key});
  final List<double> values;
  final double? maximum;
  static const colors = [mint, purple, amber, Color(0xff7bbdff)];
  @override
  Widget build(BuildContext context) {
    final sum = values.fold(0.0, (a, b) => a + b);
    final scale = maximum ?? sum;
    return LayoutBuilder(
      builder: (context, box) => ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: ColoredBox(
          color: line,
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                for (var i = 0; i < values.length; i++)
                  SizedBox(
                    width: scale <= 0
                        ? 0
                        : box.maxWidth * (values[i] / scale).clamp(0, 1),
                    child: ColoredBox(color: colors[i]),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
