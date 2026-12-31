import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/services/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/offline_banner.dart';
import '../data/driver_repository.dart';
import '../state/driver_state.dart';
import 'driver_dashboard_screen.dart';
import 'driver_earnings_screen.dart';
import 'driver_profile_screen.dart';
import 'driver_trip_history_screen.dart';
import 'driver_trip_screen.dart';

class DriverShell extends ConsumerStatefulWidget {
  const DriverShell({super.key});

  @override
  ConsumerState<DriverShell> createState() => _DriverShellState();
}

class _DriverShellState extends ConsumerState<DriverShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    ref.listen(notificationTapEventsProvider, (_, next) {
      if (next.valueOrNull == '/driver') {
        setState(() => _index = 0);
        ref.invalidate(driverOffersProvider);
      }
    });
    ref.listen<AsyncValue<List<DriverOffer>>>(driverOffersProvider, (_, next) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      for (final offer in next.valueOrNull ?? const <DriverOffer>[]) {
        if (offer.assignmentId != null && offer.expiresAt != null) {
          unawaited(alertDriver(offer.assignmentId!, offer.expiresAt!));
        }
      }
    });
    final offers = ref.watch(driverOffersProvider).valueOrNull ?? const [];
    final active = ref.watch(driverActiveTripsProvider).valueOrNull ?? const [];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const OfflineBanner(),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: const [
                  DriverDashboardScreen(),
                  DriverEarningsScreen(),
                  DriverTripHistoryScreen(),
                  DriverProfileScreen(),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: Badge(
              isLabelVisible: offers.isNotEmpty || active.isNotEmpty,
              backgroundColor: AppColors.lime,
              child: const Icon(Icons.dashboard_outlined),
            ),
            selectedIcon: const Icon(Icons.dashboard),
            label: 'Drive',
          ),
          const NavigationDestination(
            icon: Icon(Icons.payments_outlined),
            selectedIcon: Icon(Icons.payments),
            label: 'Earnings',
          ),
          const NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'History',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

/// Router entry for `/driver/trip/:id`.
class DriverTripScreen extends ConsumerWidget {
  const DriverTripScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(driverTripProvider(bookingId));
    return trip.when(
      loading: () =>
          const Scaffold(body: LoadingView(message: 'Loading trip…')),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(message: AppFailure.from(e).message),
      ),
      data: (value) {
        if (value == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              icon: Icons.search_off,
              title: 'Trip not available',
              message: 'This trip is no longer assigned to you.',
            ),
          );
        }
        return DriverTripView(detail: value);
      },
    );
  }
}
