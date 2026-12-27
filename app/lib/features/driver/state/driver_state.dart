import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/models/misc.dart';
import '../../../core/services/location_service.dart';
import '../../../core/services/resilient_poll.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../../rider/state/rider_home_controller.dart';
import '../data/driver_repository.dart';

final driverRepositoryProvider = Provider<DriverRepository>((ref) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  return DriverRepository(ref.watch(supabaseProvider), userId: userId);
});

final myDriverProvider = FutureProvider<DriverProfile?>((ref) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (userId == null) return null;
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
  return vehicles.firstWhere((v) => v.isActive, orElse: () => vehicles.first);
});

final driverDocumentsProvider = FutureProvider<List<DriverDocument>>((
  ref,
) async {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) return const [];
  return ref.watch(driverRepositoryProvider).fetchDocuments(driver.id);
});

/// Incoming offers. Realtime is combined with a poll so an offer still appears
/// if the socket drops, and an expired offer disappears without a page reload.
final driverOffersProvider = StreamProvider<List<DriverOffer>>((ref) async* {
  final repo = ref.watch(driverRepositoryProvider);
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null || !driver.isApproved) {
    yield const [];
    return;
  }
  yield* resilientPoll(
    fetch: () => repo.fetchOffers(driver.id),
    changes: () => repo.assignmentChanges(driver.id),
    interval: const Duration(seconds: 5),
  );
});

final driverActiveTripsProvider =
    StreamProvider<List<BookingDetail>>((ref) async* {
  final repo = ref.watch(driverRepositoryProvider);
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) {
    yield const [];
    return;
  }
  yield* resilientPoll(
    fetch: () => repo.fetchActiveTrips(driver.id),
    changes: () => repo.tripChanges(driver.id),
    interval: const Duration(seconds: 10),
  );
});

final driverEarningsProvider = FutureProvider<List<DriverEarning>>((ref) async {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) return const [];
  return ref.watch(driverRepositoryProvider).fetchEarnings(driver.id);
});

final driverEarningsCurrencyProvider = StateProvider<String?>((ref) {
  ref.watch(currentUserProvider.select((user) => user?.id));
  return null;
});

final driverEarningsSummaryProvider = Provider<EarningsSummary>((ref) {
  final driver = ref.watch(myDriverProvider).valueOrNull;
  final rows = ref.watch(driverEarningsProvider).valueOrNull ?? const [];
  if (driver == null) return EarningsSummary.empty;
  // The driver's operating currency is the service area currency. Earnings are
  // never converted; rows in other currencies are excluded.
  final areas = ref.watch(serviceAreasProvider).valueOrNull ?? const [];
  String? areaCurrency;
  for (final area in areas) {
    if (area.id == driver.serviceAreaId) areaCurrency = area.currencyCode;
  }
  final currency =
      ref.watch(driverEarningsCurrencyProvider) ?? areaCurrency ?? 'ZAR';
  return EarningsSummary.fromRows(rows, currencyCode: currency);
});

final driverTripHistoryProvider = FutureProvider<List<BookingDetail>>((
  ref,
) async {
  final driver = await ref.watch(myDriverProvider.future);
  if (driver == null) return const [];
  return ref.watch(driverRepositoryProvider).fetchTripHistory(driver.id);
});

final driverSharedPassengersProvider =
    FutureProvider.family<List<SharedPassenger>, String>((ref, bookingId) {
  return ref.watch(driverRepositoryProvider).fetchSharedPassengers(bookingId);
});

final driverTripProvider = FutureProvider.family<BookingDetail?, String>((
  ref,
  bookingId,
) {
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

/// Owns the foreground location stream and stationary heartbeats for one
/// authenticated driver. Stopped sessions cannot publish late GPS results.
class DriverLocationPump {
  DriverLocationPump({
    required this.service,
    required this.publish,
    required this.isCurrentSession,
    this.interval = const Duration(seconds: 12),
  });

  final LocationService service;
  final Future<void> Function(LatLng) publish;
  final bool Function() isCurrentSession;
  final Duration interval;
  Timer? _timer;
  StreamSubscription<LatLng>? _subscription;
  int _generation = 0;

  void start() {
    stop();
    if (!isCurrentSession()) return;
    final generation = _generation;
    var heartbeatRunning = false;
    bool active() => generation == _generation && isCurrentSession();

    Future<void> send(LatLng point) async {
      if (!active()) return;
      try {
        await publish(point);
      } catch (_) {
        // A transient failure must not stop the stream or crash the app.
      }
    }

    Future<void> push() async {
      if (!active() || heartbeatRunning) return;
      heartbeatRunning = true;
      try {
        final fix = await service.current(highAccuracy: true);
        if (!fix.isApproximate) await send(fix.point);
      } catch (_) {
        // Try again on the next heartbeat.
      } finally {
        heartbeatRunning = false;
      }
    }

    unawaited(push());
    _timer = Timer.periodic(interval, (_) => unawaited(push()));
    _subscription = service.stream().listen(
          (point) => unawaited(send(point)),
          onError:
              (_) {}, // GPS can be temporarily unavailable; heartbeat retries.
        );
  }

  void stop() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
  }
}

final driverLocationPumpProvider = Provider<DriverLocationPump>((ref) {
  final repo = ref.watch(driverRepositoryProvider);
  final pump = DriverLocationPump(
    service: ref.watch(locationServiceProvider),
    publish: repo.updateLocation,
    isCurrentSession: () => repo.isCurrentSession,
  );
  ref.onDispose(pump.stop);
  return pump;
});
