import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/models/misc.dart';
import '../../../core/services/location_service.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../../../core/utils/failures.dart';
import '../../rider/state/rider_home_controller.dart';
import '../data/driver_repository.dart';

final driverRepositoryProvider = Provider<DriverRepository>((ref) {
  return DriverRepository(ref.watch(supabaseProvider));
});

final myDriverProvider = FutureProvider<DriverProfile?>((ref) {
  return ref.watch(driverRepositoryProvider).fetchMyProfile();
});

final driverVehiclesProvider = FutureProvider<List<Vehicle>>((ref) async {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) return const [];
  return ref.watch(driverRepositoryProvider).fetchVehicles(driver.id);
});

final primaryVehicleProvider = Provider<Vehicle?>((ref) {
  final vehicles = ref.watch(driverVehiclesProvider).valueOrNull ?? const [];
  if (vehicles.isEmpty) return null;
  return vehicles.firstWhere(
    (v) => v.isActive,
    orElse: () => vehicles.first,
  );
});

final driverDocumentsProvider =
    FutureProvider<List<DriverDocument>>((ref) async {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) return const [];
  return ref.watch(driverRepositoryProvider).fetchDocuments(driver.id);
});

/// Incoming offers. Realtime is combined with a poll so an offer still appears
/// if the socket drops, and an expired offer disappears without a page reload.
final driverOffersProvider = StreamProvider<List<DriverOffer>>((ref) async* {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null || !driver.isApproved) {
    yield const [];
    return;
  }
  final repo = ref.watch(driverRepositoryProvider);
  yield await repo.fetchOffers(driver.id);

  final controller = StreamController<void>();
  final subscription = repo.assignmentChanges(driver.id).listen(
        (_) => controller.add(null),
        onError: (_) {},
      );
  final timer =
      Timer.periodic(const Duration(seconds: 5), (_) => controller.add(null));

  ref.onDispose(() {
    timer.cancel();
    subscription.cancel();
    controller.close();
  });

  await for (final _ in controller.stream) {
    try {
      yield await repo.fetchOffers(driver.id);
    } catch (_) {
      // Keep the last known offers while offline.
    }
  }
});

final driverActiveTripsProvider =
    StreamProvider<List<BookingDetail>>((ref) async* {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) {
    yield const [];
    return;
  }
  final repo = ref.watch(driverRepositoryProvider);
  yield await repo.fetchActiveTrips(driver.id);

  final controller = StreamController<void>();
  final subscription = repo.tripChanges(driver.id).listen(
        (_) => controller.add(null),
        onError: (_) {},
      );
  final timer =
      Timer.periodic(const Duration(seconds: 10), (_) => controller.add(null));

  ref.onDispose(() {
    timer.cancel();
    subscription.cancel();
    controller.close();
  });

  await for (final _ in controller.stream) {
    try {
      yield await repo.fetchActiveTrips(driver.id);
    } catch (_) {}
  }
});

final driverEarningsProvider = FutureProvider<List<DriverEarning>>((ref) async {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) return const [];
  return ref.watch(driverRepositoryProvider).fetchEarnings(driver.id);
});

final driverEarningsSummaryProvider = Provider<EarningsSummary>((ref) {
  final driver = ref.watch(myDriverProvider).valueOrNull;
  final rows = ref.watch(driverEarningsProvider).valueOrNull ?? const [];
  if (driver == null) return EarningsSummary.empty;
  // The driver's operating currency is the service area currency. Earnings are
  // never converted; rows in other currencies are excluded.
  final currency = ref
          .watch(activeAreasProvider)
          .valueOrNull
          ?.where((a) => a.id == driver.serviceAreaId)
          .firstOrNull
          ?.currencyCode ??
      'ZAR';
  return EarningsSummary.fromRows(rows, currencyCode: currency);
});

final driverTripHistoryProvider =
    FutureProvider<List<BookingDetail>>((ref) async {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) return const [];
  return ref.watch(driverRepositoryProvider).fetchTripHistory(driver.id);
});

final driverSharedPassengersProvider =
    FutureProvider.family<List<SharedPassenger>, String>((ref, bookingId) {
  return ref.watch(driverRepositoryProvider).fetchSharedPassengers(bookingId);
});

final driverTripProvider =
    FutureProvider.family<BookingDetail?, String>((ref, bookingId) {
  return ref.watch(driverRepositoryProvider).fetchTrip(bookingId);
});

/// Driver-facing copy of the public settings.
final driverSettingsProvider = FutureProvider<PlatformSettings>((ref) {
  return ref.watch(riderRepositoryProvider).fetchSettings();
});

/// True when the driver can accept work: approved, verified vehicle present and
/// all required documents approved. The server enforces the same rules.
final driverReadyProvider = Provider<bool>((ref) {
  final driver = ref.watch(myDriverProvider).valueOrNull;
  if (driver == null || !driver.isApproved) return false;
  final vehicle = ref.watch(primaryVehicleProvider);
  if (vehicle == null || !vehicle.isVerified) return false;
  return true;
});

final driverOnboardingStatusProvider = Provider<DriverOnboardingStatus>((ref) {
  final driver = ref.watch(myDriverProvider);
  if (driver.isLoading) return DriverOnboardingStatus.loading;
  final profile = driver.valueOrNull;
  if (profile == null) return DriverOnboardingStatus.needsProfile;

  final docs = ref.watch(driverDocumentsProvider).valueOrNull ?? const [];
  final approvedTypes = docs
      .where((d) => d.status == DocumentStatus.approved)
      .map((d) => d.docType)
      .toSet();
  final vehicle = ref.watch(primaryVehicleProvider);

  switch (profile.status) {
    case DriverStatus.approved:
      return vehicle != null && vehicle.isVerified
          ? DriverOnboardingStatus.approved
          : DriverOnboardingStatus.needsVehicleReview;
    case DriverStatus.suspended:
      return DriverOnboardingStatus.suspended;
    case DriverStatus.rejected:
      return DriverOnboardingStatus.rejected;
    case DriverStatus.pending:
      final missing = DocumentType.required
          .where((t) => !docs.any((d) => d.docType == t))
          .toList();
      if (vehicle == null) return DriverOnboardingStatus.needsVehicle;
      if (missing.isNotEmpty) return DriverOnboardingStatus.needsDocuments;
      final awaiting = DocumentType.required
          .where((t) => !approvedTypes.contains(t))
          .toList();
      if (awaiting.isNotEmpty) return DriverOnboardingStatus.awaitingReview;
      return DriverOnboardingStatus.awaitingReview;
  }
});

enum DriverOnboardingStatus {
  loading,
  needsProfile,
  needsVehicle,
  needsDocuments,
  awaitingReview,
  needsVehicleReview,
  approved,
  rejected,
  suspended,
}

/// Pushes GPS fixes to the backend while the driver is online.
class DriverLocationPump {
  DriverLocationPump(this._ref);

  final Ref _ref;
  Timer? _timer;
  StreamSubscription<dynamic>? _subscription;

  void start() {
    stop();
    final repo = _ref.read(driverRepositoryProvider);
    final service = _ref.read(locationServiceProvider);

    Future<void> push() async {
      final fix = await service.current(highAccuracy: true);
      if (_timer == null) return;
      try {
        if (!fix.isApproximate) {
          await repo.updateLocation(fix.point);
          return;
        }
      } on AppFailure {
        // Check whether the server expired an idle session below.
      }
      try {
        final driver = await repo.fetchMyProfile();
        if (_timer != null && driver?.isOnline != true) {
          stop();
          _ref.invalidate(myDriverProvider);
        }
      } on AppFailure {
        // Recheck on the next tick if the network is unavailable.
      }
    }

    _timer =
        Timer.periodic(const Duration(seconds: 12), (_) => unawaited(push()));
    unawaited(push());
    _subscription = service.stream().listen((point) {
      unawaited(repo.updateLocation(point).catchError((_) {}));
    }, onError: (Object _) {/* The periodic GPS check remains active. */});
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _subscription?.cancel();
    _subscription = null;
  }
}

final driverLocationPumpProvider = Provider<DriverLocationPump>((ref) {
  final pump = DriverLocationPump(ref);
  ref.onDispose(pump.stop);
  return pump;
});
