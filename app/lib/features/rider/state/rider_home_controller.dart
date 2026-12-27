import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/booking.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/models/misc.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../../../core/services/resilient_poll.dart';
import '../../../core/utils/failures.dart';
import '../data/rider_repository.dart';

final riderRepositoryProvider = Provider<RiderRepository>((ref) {
  // Invalidate all dependent account reads and streams when the user changes.
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  return RiderRepository(ref.watch(supabaseProvider), userId: userId);
});

final serviceAreasProvider = FutureProvider<List<ServiceArea>>((ref) {
  return ref.watch(riderRepositoryProvider).fetchActiveAreas();
});

final serviceCoverageProvider = FutureProvider<ServiceCoverage>((ref) {
  return ref.watch(riderRepositoryProvider).fetchCoverage();
});

final riderServiceAreaProvider = FutureProvider<ServiceArea?>((ref) async {
  final pickup = ref.watch(riderHomeProvider.select((state) => state.pickup));
  final coverage = await ref.watch(serviceCoverageProvider.future);
  return coverage.areaFor(pickup);
});

final servicesForAreaProvider =
    FutureProvider.family<List<SlideService>, String>(
  (ref, areaId) => ref.watch(riderRepositoryProvider).fetchServices(areaId),
);

final servicesProvider = FutureProvider<List<SlideService>>((ref) async {
  final area = await ref.watch(riderServiceAreaProvider.future);
  if (area == null) return const [];
  return ref.watch(servicesForAreaProvider(area.id).future);
});

final pricingProvider = FutureProvider<List<PricingRule>>((ref) async {
  final area = await ref.watch(riderServiceAreaProvider.future);
  if (area == null) return const [];
  return ref.watch(riderRepositoryProvider).fetchPricing(area.id);
});

final platformSettingsProvider = FutureProvider<PlatformSettings>((ref) {
  return ref.watch(riderRepositoryProvider).fetchSettings();
});

class HomeState {
  const HomeState({
    required this.pickup,
    this.pickupLabel = 'Default pickup – set your location',
    this.dropoff,
    this.dropoffLabel,
    this.quotes = const {},
    this.quoting = false,
    this.quoteError,
    this.selectedServiceId,
    this.paymentMethod = PaymentMethod.cash,
    this.passengerCount = 1,
    this.currencyCode = 'ZAR',
  });

  final LatLng pickup;
  final String pickupLabel;
  final LatLng? dropoff;
  final String? dropoffLabel;
  final Map<String, FareQuote> quotes;
  final bool quoting;
  final String? quoteError;
  final String? selectedServiceId;
  final PaymentMethod paymentMethod;
  final int passengerCount;
  final String currencyCode;

  bool get ready => dropoff != null && quotes.isNotEmpty;

  FareQuote? get selectedQuote =>
      selectedServiceId == null ? null : quotes[selectedServiceId];

  HomeState copyWith({
    LatLng? pickup,
    String? pickupLabel,
    LatLng? dropoff,
    String? dropoffLabel,
    Map<String, FareQuote>? quotes,
    bool? quoting,
    String? quoteError,
    bool clearError = false,
    String? selectedServiceId,
    bool clearSelection = false,
    PaymentMethod? paymentMethod,
    int? passengerCount,
    String? currencyCode,
  }) {
    return HomeState(
      pickup: pickup ?? this.pickup,
      pickupLabel: pickupLabel ?? this.pickupLabel,
      dropoff: dropoff ?? this.dropoff,
      dropoffLabel: dropoffLabel ?? this.dropoffLabel,
      quotes: quotes ?? this.quotes,
      quoting: quoting ?? this.quoting,
      quoteError: clearError ? null : (quoteError ?? this.quoteError),
      selectedServiceId:
          clearSelection ? null : (selectedServiceId ?? this.selectedServiceId),
      paymentMethod: paymentMethod ?? this.paymentMethod,
      passengerCount: passengerCount ?? this.passengerCount,
      currencyCode: currencyCode ?? this.currencyCode,
    );
  }
}

final riderHomeProvider = StateNotifierProvider<RiderHomeController, HomeState>(
  (ref) {
    ref.watch(currentUserProvider.select((user) => user?.id));
    return RiderHomeController(ref);
  },
);

class RiderHomeController extends StateNotifier<HomeState> {
  RiderHomeController(this.ref)
      : super(
          const HomeState(
            pickup: LatLng(AppConfig.defaultLat, AppConfig.defaultLng),
          ),
        );

  final Ref ref;
  int _quoteRequestVersion = 0;

  void setPickup(LatLng point, {String label = 'Current location'}) {
    state = state.copyWith(
      pickup: point,
      pickupLabel: label,
      quotes: const {},
      clearError: true,
      clearSelection: true,
    );
    if (state.dropoff != null) {
      unawaited(refreshQuotes());
    }
  }

  void setDropoff(LatLng point, {String? label}) {
    state = state.copyWith(
      dropoff: point,
      dropoffLabel: label ?? 'Pin on map',
      quotes: const {},
      clearSelection: true,
      clearError: true,
    );
    unawaited(refreshQuotes());
  }

  void clearDropoff() {
    _quoteRequestVersion++;
    state = HomeState(pickup: state.pickup, pickupLabel: state.pickupLabel);
  }

  void swap() {
    final dropoff = state.dropoff;
    if (dropoff == null) return;
    final newPickup = dropoff;
    final newPickupLabel = state.dropoffLabel ?? 'Drop-off';
    final newDropoff = state.pickup;
    final newDropoffLabel = state.pickupLabel;
    state = state.copyWith(
      pickup: newPickup,
      pickupLabel: newPickupLabel,
      dropoff: newDropoff,
      dropoffLabel: newDropoffLabel,
      quotes: const {},
      clearSelection: true,
    );
    unawaited(refreshQuotes());
  }

  void selectService(String serviceId) {
    state = state.copyWith(selectedServiceId: serviceId);
  }

  void setPaymentMethod(PaymentMethod method) {
    state = state.copyWith(paymentMethod: method);
  }

  void setPassengerCount(int count) {
    final next = count.clamp(1, 4).toInt();
    if (next == state.passengerCount) return;
    state = state.copyWith(passengerCount: next, quotes: const {});
    if (state.dropoff != null) unawaited(refreshQuotes());
  }

  void setCurrencyCode(String currencyCode) {
    final next = currencyCode.toUpperCase();
    if (!const {'USD', 'ZAR'}.contains(next) || next == state.currencyCode) {
      return;
    }
    state = state.copyWith(currencyCode: next, quotes: const {});
    if (state.dropoff != null) unawaited(refreshQuotes());
  }

  /// Requests a server quote for every available service. Quotes are
  /// authoritative: the app never computes the payable fare itself.
  Future<void> refreshQuotes() async {
    final requestVersion = ++_quoteRequestVersion;
    final snapshot = state;
    final dropoff = snapshot.dropoff;
    if (dropoff == null) return;

    state = state.copyWith(quoting: true, quotes: const {}, clearError: true);
    List<SlideService> services;
    try {
      final coverage = await ref.read(serviceCoverageProvider.future);
      if (!mounted || requestVersion != _quoteRequestVersion) return;
      final area = coverage.areaFor(snapshot.pickup);
      if (area == null) {
        state = state.copyWith(
          quoting: false,
          clearSelection: true,
          quoteError: 'Your pickup is outside SLIDE’s active service coverage.',
        );
        return;
      }
      services = await ref.read(servicesForAreaProvider(area.id).future);
      if (!mounted || requestVersion != _quoteRequestVersion) return;
      if (services.isEmpty) {
        state = state.copyWith(
          quoting: false,
          clearSelection: true,
          quoteError: 'No active ride services are configured for this area.',
        );
        return;
      }
    } catch (e) {
      if (!mounted || requestVersion != _quoteRequestVersion) return;
      state = state.copyWith(
        quoting: false,
        clearSelection: true,
        quoteError: AppFailure.from(e).message,
      );
      return;
    }
    final repo = ref.read(riderRepositoryProvider);
    final results = <String, FareQuote>{};
    String? firstError;

    await Future.wait(
      services.map((service) async {
        try {
          final quote = await repo.quote(
            serviceId: service.id,
            pickup: snapshot.pickup,
            dropoff: dropoff,
            pickupAddress: snapshot.pickupLabel,
            dropoffAddress: snapshot.dropoffLabel,
            passengerCount: snapshot.passengerCount,
            currencyCode: snapshot.currencyCode,
          );
          results[service.id] = quote;
        } on AppFailure catch (e) {
          firstError ??= e.message;
        } catch (e) {
          firstError ??= AppFailure.from(e).message;
        }
      }),
    );

    if (!mounted || requestVersion != _quoteRequestVersion) return;

    final selected = snapshot.selectedServiceId != null &&
            results.containsKey(snapshot.selectedServiceId)
        ? snapshot.selectedServiceId
        : results.keys.firstOrNull;

    state = state.copyWith(
      quoting: false,
      quotes: results,
      selectedServiceId: selected,
      clearSelection: selected == null,
      quoteError: results.isEmpty ? firstError : null,
    );
  }

  void reset() {
    _quoteRequestVersion++;
    state = HomeState(pickup: state.pickup, pickupLabel: state.pickupLabel);
  }
}

/// Active booking for the signed-in rider. Realtime updates are combined with a
/// slow poll so a dropped socket, app resume or reconnect still converges.
final activeBookingProvider = StreamProvider<BookingDetail?>((ref) async* {
  final user = ref.watch(currentUserProvider.select((user) => user?.id));
  if (user == null) {
    yield null;
    return;
  }
  final repo = ref.watch(riderRepositoryProvider);
  yield* resilientPoll(
    fetch: repo.fetchCurrentBooking,
    changes: repo.bookingChanges,
    interval: const Duration(seconds: 15),
  );
});

final bookingHistoryProvider = FutureProvider<List<BookingDetail>>((ref) {
  return ref.watch(riderRepositoryProvider).fetchHistory();
});

final availableDriversProvider =
    FutureProvider.family<List<AvailableDriver>, String>((ref, bookingId) {
  return ref.watch(riderRepositoryProvider).fetchAvailableDrivers(bookingId);
});

final pendingDriverOfferProvider =
    FutureProvider.family<PendingDriverOffer?, String>((ref, bookingId) {
  return ref.watch(riderRepositoryProvider).fetchPendingDriverOffer(bookingId);
});

final bookingDetailProvider = FutureProvider.family<BookingDetail?, String>((
  ref,
  id,
) {
  return ref.watch(riderRepositoryProvider).fetchBooking(id);
});

final bookingEventsProvider = FutureProvider.family<List<BookingEvent>, String>(
  (ref, id) {
    return ref.watch(riderRepositoryProvider).fetchEvents(id);
  },
);

final bookingPaymentProvider = FutureProvider.family<Payment?, String>((
  ref,
  bookingId,
) {
  return ref.watch(riderRepositoryProvider).fetchPayment(bookingId);
});

/// Live driver position for an active trip.
final driverLocationProvider = StreamProvider.family<LatLng?, String>((
  ref,
  driverId,
) {
  return ref.watch(riderRepositoryProvider).driverLocation(driverId);
});

final enabledPaymentMethodsProvider = Provider<List<PaymentMethod>>((ref) {
  // Beitbridge launch is deliberately cash-only. Digital methods remain disabled
  // until their providers are onboarded and verified end to end.
  return const [PaymentMethod.cash];
});

/// Terminal trips stay on screen until the rider acknowledges them. Dismissal
/// is per-session: the booking itself remains in history on the server.
final dismissedBookingProvider = StateProvider<Set<String>>((ref) {
  ref.watch(currentUserProvider.select((user) => user?.id));
  return <String>{};
});

/// A dismissed receipt stays in history; only a terminal trip may be hidden.
BookingDetail? visibleBooking(BookingDetail? detail, Set<String> dismissed) {
  if (detail == null) return null;
  if (detail.booking.status.isTerminal &&
      dismissed.contains(detail.booking.id)) {
    return null;
  }
  return detail;
}
