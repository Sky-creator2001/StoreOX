import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/database/database_provider.dart';
import '../core/licensing/license_providers.dart';
import '../features/activation/presentation/activation_screen.dart';
import '../features/auth/data/auth_session_provider.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/products/presentation/products_screen.dart';
import '../features/inventory/presentation/inventory_screen.dart';
import '../features/sales/presentation/sales_screen.dart';
import '../features/dashboard/presentation/overview_screen.dart';
import '../features/reports/presentation/reports_screen.dart';
import '../features/pos/presentation/pos_screen.dart';
import '../features/settings/presentation/store_settings_screen.dart';
import '../features/barcode/presentation/barcode_generator_screen.dart';
import 'theme.dart';

class StoreOxApp extends ConsumerStatefulWidget {
  const StoreOxApp({super.key});

  @override
  ConsumerState<StoreOxApp> createState() => _StoreOxAppState();
}

class _StoreOxAppState extends ConsumerState<StoreOxApp> {
  static final _router = GoRouter(
    initialLocation: '/',
    routes: [
      ShellRoute(
        builder: (context, state, child) => _StoreShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (_, state) =>
                _animatedPage(state, const OverviewScreen()),
          ),
          GoRoute(
            path: '/pos',
            pageBuilder: (_, state) => _animatedPage(state, const PosScreen()),
          ),
          GoRoute(
            path: '/products',
            pageBuilder: (_, state) =>
                _animatedPage(state, const ProductsScreen()),
          ),
          GoRoute(
            path: '/inventory',
            pageBuilder: (_, state) =>
                _animatedPage(state, const InventoryScreen()),
          ),
          GoRoute(
            path: '/sales',
            pageBuilder: (_, state) =>
                _animatedPage(state, const SalesScreen()),
          ),
          GoRoute(
            path: '/barcode-generator',
            pageBuilder: (_, state) => _animatedPage(
              state,
              BarcodeGeneratorScreen(
                initialProductId: state.uri.queryParameters['product'],
                initialSearch: state.uri.queryParameters['q'],
              ),
            ),
          ),
          GoRoute(
            path: '/reports',
            pageBuilder: (_, state) =>
                _animatedPage(state, const ReportsScreen()),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (_, state) =>
                _animatedPage(state, const StoreSettingsScreen()),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    // Activation comes before everything else: an installation without a
    // product key never reaches the till, the catalogue or the database UI.
    final license = ref.watch(licenseStatusProvider);
    return license.when(
      data: (status) => status.isActivated
          ? _buildSignedInOrLogin()
          : _shell(ActivationScreen(
              status: status,
              onActivated: () => ref.invalidate(licenseStatusProvider),
            )),
      loading: () => _shell(
        const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      error: (error, stackTrace) => _shell(
        Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text('StoreOX could not check its activation.\n$error'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _shell(Widget home) => MaterialApp(
    title: 'StoreOX',
    debugShowCheckedModeBanner: false,
    theme: StoreOxTheme.light,
    home: home,
  );

  Widget _buildSignedInOrLogin() {
    if (!ref.watch(authSessionProvider)) {
      return MaterialApp(
        title: 'StoreOX',
        debugShowCheckedModeBanner: false,
        theme: StoreOxTheme.light,
        home: LoginScreen(
          onSignedIn: () => ref.read(authSessionProvider.notifier).signIn(),
        ),
      );
    }
    final bootstrap = ref.watch(storeBootstrapProvider);
    return bootstrap.when(
      data: (_) => MaterialApp.router(
        title: 'StoreOX',
        debugShowCheckedModeBanner: false,
        theme: StoreOxTheme.light,
        routerConfig: _router,
      ),
      loading: () => MaterialApp(
        title: 'StoreOX',
        theme: StoreOxTheme.light,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      error: (error, stackTrace) => MaterialApp(
        title: 'StoreOX',
        theme: StoreOxTheme.light,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text('StoreOX could not open its local database.\n$error'),
            ),
          ),
        ),
      ),
    );
  }
}

Page<void> _animatedPage(
  GoRouterState state,
  Widget child,
) => CustomTransitionPage<void>(
  key: state.pageKey,
  transitionDuration: const Duration(milliseconds: 320),
  reverseTransitionDuration: const Duration(milliseconds: 220),
  child: child,
  transitionsBuilder: (context, animation, secondaryAnimation, child) {
    final entering = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    final leaving = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeInCubic,
    );
    return AnimatedBuilder(
      animation: Listenable.merge([entering, leaving]),
      child: child,
      builder: (context, child) {
        final opacity = (entering.value * (1 - leaving.value)).clamp(0.0, 1.0);
        final horizontalOffset = 18 * (1 - entering.value) - 18 * leaving.value;
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(horizontalOffset, 0),
            child: child,
          ),
        );
      },
    );
  },
);

class _StoreShell extends StatelessWidget {
  const _StoreShell({required this.child});
  final Widget child;

  static const _items = <({String label, String path, IconData icon})>[
    (label: 'Overview', path: '/', icon: Icons.space_dashboard_outlined),
    (label: 'Point of sale', path: '/pos', icon: Icons.point_of_sale_outlined),
    (label: 'Products', path: '/products', icon: Icons.inventory_2_outlined),
    (label: 'Inventory', path: '/inventory', icon: Icons.warehouse_outlined),
    (label: 'Sales', path: '/sales', icon: Icons.receipt_long_outlined),
    (
      label: 'Barcode Generator',
      path: '/barcode-generator',
      icon: Icons.qr_code_2_outlined,
    ),
    (label: 'Reports', path: '/reports', icon: Icons.bar_chart_outlined),
    (label: 'Settings', path: '/settings', icon: Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).matchedLocation;
    final selected = _items
        .indexWhere((item) => item.path == location)
        .clamp(0, _items.length - 1);
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: true,
            minExtendedWidth: 224,
            selectedIndex: selected,
            onDestinationSelected: (index) => context.go(_items[index].path),
            leading: const Padding(
              padding: EdgeInsets.fromLTRB(16, 20, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.storefront, color: StoreOxTheme.accent),
                      SizedBox(width: 10),
                      Text(
                        'StoreOX',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: EdgeInsets.only(left: 34, top: 2),
                    child: Text(
                      'Powered by Aventech',
                      style: TextStyle(fontSize: 10, color: Colors.black54),
                    ),
                  ),
                ],
              ),
            ),
            destinations: [
              for (final item in _items)
                NavigationRailDestination(
                  icon: Icon(item.icon),
                  label: Text(item.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: child),
        ],
      ),
    );
  }
}
