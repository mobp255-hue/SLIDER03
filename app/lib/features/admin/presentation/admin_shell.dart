import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_logo.dart';
import '../../auth/state/auth_state.dart';
import 'admin_audit_screen.dart';
import 'admin_drivers_screen.dart';
import 'admin_finance_screen.dart';
import 'admin_live_screen.dart';
import 'admin_overview_screen.dart';
import 'admin_pricing_screen.dart';
import 'admin_riders_screen.dart';
import 'admin_settings_screen.dart';

/// Blocks the admin shell for accounts without an admin role. RLS would already
/// deny their queries, but a clear message beats a wall of failed requests.
class AdminGate extends ConsumerWidget {
  const AdminGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return session.when(
      loading: () => const Scaffold(
        body: LoadingView(message: 'Checking access…'),
      ),
      error: (e, _) => Scaffold(body: ErrorView(message: '$e')),
      data: (info) {
        if (info?.isAdmin != true) {
          return Scaffold(
            body: ErrorView(
              message: 'This area is for SLIDE administrators.',
              onRetry: () => context.go('/home'),
            ),
          );
        }
        return const AdminShell();
      },
    );
  }
}

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  int _index = 0;

  static const _items = [
    _NavItem('Overview', Icons.space_dashboard_outlined, Icons.space_dashboard),
    _NavItem('Drivers', Icons.badge_outlined, Icons.badge),
    _NavItem('Riders', Icons.people_outline, Icons.people),
    _NavItem('Live ops', Icons.radar_outlined, Icons.radar),
    _NavItem('Pricing', Icons.price_change_outlined, Icons.price_change),
    _NavItem('Finance', Icons.account_balance_wallet_outlined,
        Icons.account_balance_wallet),
    _NavItem('Settings', Icons.tune_outlined, Icons.tune),
    _NavItem('Audit', Icons.history_outlined, Icons.history),
  ];

  static const _pages = [
    AdminOverviewScreen(),
    AdminDriversScreen(),
    AdminRidersScreen(),
    AdminLiveScreen(),
    AdminPricingScreen(),
    AdminFinanceScreen(),
    AdminSettingsScreen(),
    AdminAuditScreen(),
  ];

  Future<void> _signOut() async {
    await ref.read(authRepositoryProvider).signOut();
    ref.invalidate(sessionProvider);
    if (mounted) context.go('/welcome');
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 960;
    final session = ref.watch(sessionProvider).valueOrNull;

    if (!wide) {
      return Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              const SlideLogo(size: 26),
              const SizedBox(width: 10),
              Text(_items[_index].label.toUpperCase()),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        drawer: Drawer(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      const SlideLogo(size: 34),
                      const SizedBox(width: 10),
                      Text('SLIDE ADMIN',
                          style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                ),
                const Divider(height: 1),
                for (var i = 0; i < _items.length; i++)
                  ListTile(
                    leading: Icon(_items[i].icon),
                    title: Text(_items[i].label),
                    selected: i == _index,
                    onTap: () {
                      setState(() => _index = i);
                      Navigator.of(context).pop();
                    },
                  ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    session?.profile.displayName ?? '',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
        body: IndexedStack(index: _index, children: _pages),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          Container(
            color: AppColors.surface,
            child: SafeArea(
              right: false,
              child: NavigationRail(
                extended: width >= 1240,
                selectedIndex: _index,
                onDestinationSelected: (i) => setState(() => _index = i),
                labelType: width >= 1240
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: width >= 1240
                      ? Row(
                          children: [
                            const SlideLogo(size: 30),
                            const SizedBox(width: 10),
                            Text(
                              'SLIDE',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(letterSpacing: 2),
                            ),
                          ],
                        )
                      : const SlideLogo(size: 30),
                ),
                trailing: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: IconButton(
                    tooltip: 'Sign out',
                    onPressed: _signOut,
                    icon: const Icon(Icons.logout, size: 20),
                  ),
                ),
                destinations: [
                  for (final item in _items)
                    NavigationRailDestination(
                      icon: Icon(item.icon),
                      selectedIcon: Icon(item.selectedIcon),
                      label: Text(item.label),
                    ),
                ],
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: SafeArea(
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                    decoration: const BoxDecoration(
                      border:
                          Border(bottom: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          _items[_index].label,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.lime.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Text(
                            session?.profile.displayName ?? 'Administrator',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.lime,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                      child: IndexedStack(index: _index, children: _pages)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
