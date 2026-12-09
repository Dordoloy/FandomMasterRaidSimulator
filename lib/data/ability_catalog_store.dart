import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/ability_catalog.dart';
import 'ability_sheet.dart';
import 'library.dart';

const _spreadsheetId = '1ardRqVrW-XyQC2Kc16rYvyM7fk03cH9uQCR0hWtKOuo';
const _cacheKey = 'raid-ability-catalog-v1';
final _defaultExport = Uri.https(
  'docs.google.com',
  '/spreadsheets/d/$_spreadsheetId/export',
  {'format': 'csv', 'gid': '0'},
);

typedef CatalogSnapshot = ({
  List<CatalogAbility> abilities,
  Uri source,
  DateTime? updatedAt,
});

typedef CatalogStatus = ({
  CatalogSnapshot snapshot,
  bool loading,
  String? error,
});

final abilityCatalogProvider =
    StateNotifierProvider<AbilityCatalogStore, CatalogStatus>(
      (ref) =>
          AbilityCatalogStore(ref.read(libraryProvider.notifier).preferences),
    );

class AbilityCatalogStore extends StateNotifier<CatalogStatus> {
  AbilityCatalogStore(this._preferences, {http.Client Function()? client})
    : _client = client ?? http.Client.new,
      super((snapshot: _load(_preferences), loading: false, error: null));

  final SharedPreferences _preferences;
  final http.Client Function() _client;
  static String publishedLink(CatalogSnapshot snapshot) =>
      snapshot.source == _defaultExport ? '' : snapshot.source.toString();

  static CatalogSnapshot _load(SharedPreferences preferences) {
    try {
      final raw = preferences.getString(_cacheKey);
      if (raw != null) {
        final cache = jsonDecode(raw) as Map<String, dynamic>;
        final source = _exportUri(cache['source'] as String);
        return (
          abilities: _parseCatalog(cache['csv'] as String, source),
          source: source,
          updatedAt: DateTime.parse(cache['updatedAt'] as String),
        );
      }
    } catch (_) {
      // An unreadable cache can always be replaced by a fresh download.
    }
    return (
      abilities: CatalogAbility.builtIn,
      source: _defaultExport,
      updatedAt: null,
    );
  }

  Future<void> refresh({String? source}) async {
    if (state.loading) return;
    final previous = state.snapshot;
    state = (snapshot: previous, loading: true, error: null);
    http.Client? client;
    try {
      final uri = source == null ? previous.source : _exportUri(source);
      client = _client();
      final csv = await _download(
        client,
        uri,
      ).timeout(const Duration(seconds: 12));
      final abilities = _parseCatalog(csv, uri);
      final updatedAt = DateTime.now().toUtc();
      if (!await _preferences.setString(
        _cacheKey,
        jsonEncode({
          'csv': csv,
          'source': uri.toString(),
          'updatedAt': updatedAt.toIso8601String(),
        }),
      )) {
        throw const FormatException(
          'Impossible d’enregistrer le catalogue sur cet appareil.',
        );
      }
      if (mounted) {
        state = (
          snapshot: (abilities: abilities, source: uri, updatedAt: updatedAt),
          loading: false,
          error: null,
        );
      }
    } on FormatException catch (error) {
      if (mounted) {
        state = (snapshot: previous, loading: false, error: error.message);
      }
    } catch (_) {
      if (mounted) {
        state = (
          snapshot: previous,
          loading: false,
          error: 'Google Sheets est momentanément inaccessible.',
        );
      }
    } finally {
      client?.close();
    }
  }
}

List<CatalogAbility> _parseCatalog(String csv, Uri source) {
  final abilities = parseAbilitySheet(csv);
  final merged = abilities.toList();
  for (var index = 0; index < merged.length; index++) {
    final entry = merged[index];
    final preset = entry.preset;
    if ((entry.id == 'healAlly' || entry.id == 'healTeam') &&
        preset != null &&
        preset.fields.any((field) => field.key == 'chance')) {
      merged[index] = CatalogAbility(
        entry.id,
        entry.label,
        AbilityPreset([
          for (final field in preset.fields)
            if (field.key != 'chance') field,
        ], (values) => preset.build({...values, 'chance': 100})),
        hasEffects: entry.hasEffects,
      );
    }
  }
  if (source != _defaultExport) return List.unmodifiable(merged);
  for (final type in [
    AbilityType.multiHit,
    AbilityType.silence,
    AbilityType.entrySilence,
    AbilityType.strongHit,
    AbilityType.reflect,
    AbilityType.attackOnce,
  ]) {
    final builtIn = CatalogAbility.builtIn.singleWhere(
      (entry) => entry.id == type.name,
    );
    final index = merged.indexWhere((entry) => entry.id == builtIn.id);
    if (index < 0) {
      merged.add(builtIn);
    } else if (!merged[index].hasEffects) {
      merged[index] = builtIn;
    }
  }
  return List.unmodifiable(merged);
}

Uri _exportUri(String input) {
  final text = input.trim();
  if (text.isEmpty) return _defaultExport;
  final uri = Uri.tryParse(text);
  if (uri != null &&
      uri.isScheme('https') &&
      uri.host == 'docs.google.com' &&
      !uri.hasPort &&
      uri.userInfo.isEmpty) {
    if (uri.path == '/spreadsheets/d/$_spreadsheetId/export' ||
        uri.path == '/spreadsheets/d/$_spreadsheetId/edit') {
      return _defaultExport;
    }
    if (RegExp(r'^/spreadsheets/d/e/[a-zA-Z0-9_-]+/pub$').hasMatch(uri.path) &&
        RegExp(r'^\d+$').hasMatch(uri.queryParameters['gid'] ?? '')) {
      return Uri.https('docs.google.com', uri.path, {
        'gid': uri.queryParameters['gid']!,
        'single': 'true',
        'output': 'csv',
      });
    }
  }
  throw const FormatException(
    'Utilise le lien CSV d’un seul onglet publié dans Google Sheets.',
  );
}

Future<String> _download(http.Client client, Uri source) async {
  final response = await client.send(http.Request('GET', source));
  if (response.statusCode != 200 ||
      response.headers['content-type']?.contains('text/html') == true) {
    throw const FormatException(
      'La feuille est inaccessible. Vérifie le lien de lecture ou de publication CSV.',
    );
  }
  const maxBytes = 1024 * 1024;
  var size = 0;
  final csv = StringBuffer();
  final limited = response.stream.map((chunk) {
    size += chunk.length;
    if (size > maxBytes) {
      throw const FormatException('Le catalogue dépasse 1 Mo.');
    }
    return chunk;
  });
  await for (final chunk in limited.transform(utf8.decoder)) {
    csv.write(chunk);
  }
  return csv.toString();
}
