import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/driver.dart';
import '../../../core/models/misc.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../data/admin_repository.dart';

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  return AdminRepository(ref.watch(supabaseProvider));
});

final adminOverviewProvider = FutureProvider<Map<String, dynamic>>((ref) {
  return ref.watch(adminRepositoryProvider).overview();
});

class DriverFilter {
  const DriverFilter({this.status, this.search});

  final String? status;
  final String? search;

  @override
  bool operator ==(Object other) =>
      other is DriverFilter && other.status == status && other.search == search;

  @override
  int get hashCode => Object.hash(status, search);
}

final adminDriversProvider =
    FutureProvider.family<List<Map<String, dynamic>>, DriverFilter>(
        (ref, filter) {
  return ref.watch(adminRepositoryProvider).drivers(
        status: filter.status,
        search: filter.search,
      );
});

final adminDriverDocumentsProvider =
    FutureProvider.family<List<DriverDocument>, String>((ref, driverId) {
  return ref.watch(adminRepositoryProvider).documentsFor(driverId);
});

final adminDriverVehiclesProvider =
    FutureProvider.family<List<Vehicle>, String>((ref, driverId) {
  return ref.watch(adminRepositoryProvider).vehiclesFor(driverId);
});

final adminDriverEarningsProvider =
    FutureProvider.family<List<DriverEarning>, String>((ref, driverId) {
  return ref.watch(adminRepositoryProvider).earningsFor(driverId);
});

final adminRidersProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String?>((ref, search) {
  return ref.watch(adminRepositoryProvider).riders(search: search);
});

final adminLiveDriversProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(adminRepositoryProvider).liveDrivers();
});

final adminBookingsProvider =
    FutureProvider.family<List<Map<String, dynamic>>, List<String>>(
        (ref, statuses) {
  return ref.watch(adminRepositoryProvider).bookings(statuses: statuses);
});

final adminServicesProvider = FutureProvider<List<SlideService>>((ref) {
  return ref.watch(adminRepositoryProvider).services();
});

final adminPricingProvider = FutureProvider<List<PricingRule>>((ref) {
  return ref.watch(adminRepositoryProvider).pricing();
});

final adminSettingsProvider = FutureProvider<PlatformSettings>((ref) {
  return ref.watch(adminRepositoryProvider).settings();
});

final adminPaymentsProvider = FutureProvider<List<Payment>>((ref) {
  return ref.watch(adminRepositoryProvider).payments();
});

final adminEarningsProvider = FutureProvider<List<DriverEarning>>((ref) {
  return ref.watch(adminRepositoryProvider).earnings();
});

final adminAuditProvider = FutureProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(adminRepositoryProvider).auditLogs();
});

final adminCommissionProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(adminRepositoryProvider).commissionSettings();
});

final adminCurrenciesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(adminRepositoryProvider).currencies();
});

final adminAreasProvider = FutureProvider<List<ServiceArea>>((ref) {
  return ref.watch(adminRepositoryProvider).areas();
});

/// Everything the live operations screen needs, refreshed on a short cycle.
final adminLiveFeedProvider = FutureProvider<AdminLiveFeed>((ref) async {
  final repo = ref.watch(adminRepositoryProvider);
  final results = await Future.wait([
    repo.liveDrivers(),
    repo.bookings(statuses: const [
      'requested',
      'searching',
      'assigned',
      'driver_arriving',
      'driver_arrived',
      'in_progress',
    ]),
    repo.bookings(statuses: const ['no_drivers', 'expired']),
  ]);
  return AdminLiveFeed(
    drivers: results[0],
    activeBookings: results[1],
    failedBookings: results[2],
  );
});

class AdminLiveFeed {
  const AdminLiveFeed({
    required this.drivers,
    required this.activeBookings,
    required this.failedBookings,
  });

  final List<Map<String, dynamic>> drivers;
  final List<Map<String, dynamic>> activeBookings;
  final List<Map<String, dynamic>> failedBookings;
}
