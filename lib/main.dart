import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data/ability_catalog_store.dart';
import 'data/library.dart';
import 'ui/common.dart';
import 'ui/collection.dart';
import 'ui/teams.dart';
import 'ui/placement.dart';
import 'ui/recommendation.dart';
import 'ui/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  final library = await LibraryStore.open(preferences);
  final catalog = AbilityCatalogStore(preferences);
  runApp(
    ProviderScope(
      overrides: [
        libraryProvider.overrideWith((ref) => library),
        abilityCatalogProvider.overrideWith((ref) => catalog),
      ],
      child: const RaidApp(),
    ),
  );
  unawaited(catalog.refresh());
}

final router = GoRouter(
  routes: [
    ShellRoute(
      builder: (context, state, child) =>
          RaidShell(path: state.uri.path, child: child),
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const PlacementScreen(),
        ),
        GoRoute(
          path: '/recommendation',
          builder: (context, state) {
            final extra = state.extra;
            return OwnedTeamScreen(
              locationId: state.uri.queryParameters['lieu'],
              currentOrder: extra is List
                  ? extra.whereType<String>().toList()
                  : const [],
            );
          },
        ),
        GoRoute(path: '/simulation', redirect: (context, state) => '/'),
        GoRoute(
          path: '/collection',
          builder: (context, state) => CollectionScreen(
            initialTab: switch (state.uri.queryParameters['onglet']) {
              'objets' => 1,
              'lieux' => 2,
              _ => 0,
            },
          ),
        ),
        GoRoute(
          path: '/teams',
          builder: (context, state) => const TeamsScreen(),
        ),
        GoRoute(
          path: '/loadout',
          redirect: (context, state) => '/collection?onglet=objets',
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsScreen(backupOnly: true),
        ),
      ],
    ),
  ],
);

class RaidApp extends StatelessWidget {
  const RaidApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Raid Simulator',
    debugShowCheckedModeBanner: false,
    theme: raidTheme,
    routerConfig: router,
  );
}

class RaidShell extends StatelessWidget {
  const RaidShell({required this.path, required this.child, super.key});
  final String path;
  final Widget child;
  static const destinations = [
    ('/', 'Simulation', Icons.tune_rounded),
    ('/collection', 'Collection', Icons.style_outlined),
    ('/teams', 'Équipes', Icons.groups_2_outlined),
  ];
  @override
  Widget build(BuildContext context) {
    final index = destinations.indexWhere((item) => item.$1 == path);
    return Scaffold(
      appBar: AppBar(
        leading: index >= 0
            ? null
            : BackButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/');
                  }
                },
              ),
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/raid_logo.png',
                width: 38,
                height: 38,
                cacheWidth: (38 * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Raid Simulator',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (path != '/settings')
            IconButton(
              tooltip: 'Sauvegarde locale',
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.inventory_2_outlined),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(top: false, child: child),
      bottomNavigationBar: index < 0
          ? null
          : NavigationBar(
              height: 68,
              selectedIndex: index,
              onDestinationSelected: (i) => context.go(destinations[i].$1),
              destinations: [
                for (final item in destinations)
                  NavigationDestination(icon: Icon(item.$3), label: item.$2),
              ],
            ),
    );
  }
}
