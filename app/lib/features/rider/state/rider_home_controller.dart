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
import '../../../core/utils/failures.dart';
import '../data/rider_repository.dart';

final riderRepositoryProvider = Provider<RiderRepository>((ref) {
  return RiderRepository(ref.watch(supabaseProvider));
});

final activeAreasProvider = FutureProvider<List<ServiceArea>>((ref) {
  return ref.watch(riderRepositoryProvider).fetchActiveAreas();
});

ServiceArea? nearestMarket(List<ServiceArea> areas, LatLng pickup) {
  final distance = const Distance();
  ServiceArea? best;
  double shortest = double.infinity;
  for (final area in areas) {
    if (!area.isActive) continue;
    final km = distance(pickup, LatLng(area.centreLat, area.centreLng));
    if (km < shortest) {
      shortest = km;
      best = area;
    }
  }
  return best;
}

// Select the local catalogue. Server geofences still validate both endpoints.
final serviceAreaProvider = FutureProvider<ServiceArea?>((ref) async {
  final pickup = ref.watch(riderHomeProvider.select((state) => state.pickup));
  return nearestMarket(await ref.watch(activeAreasProvider.future), pickup);
});

final servicesProvider = FutureProvider<List<SlideService>>((ref) async {
  final area = await ref.watch(serviceAreaProvider.future);
  if (area == null) return const [];
  return ref.watch(riderRepositoryProvider).fetchServices(area.id);
});

final pricingProvider = FutureProvider<List<PricingRule>>((ref) async {
  final area = await ref.watch(serviceAreaProvider.future);
  if (area == null) return const [];
  return ref.watch(riderRepositoryProvider).fetchPricing(area.id);
});

final platformSettingsProvider = FutureProvider<PlatformSettings>((ref) {
  return ref.watch(riderRepositoryProvider).fetchSettings();
});

class HomeState {
  const HomeState({
    required this.pickup,
    this.pickupLabel = 'Current location',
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
    state = state.copyWith(pickup: point, pickupLabel: label);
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
      services = await ref.read(servicesProvider.future);
    } catch (e) {
      if (mounted && requestVersion == _quoteRequestVersion) {
        state = state.copyWith(
            quoting: false, quoteError: AppFailure.from(e).message);
      }
      return;
    }
    if (!mounted || requestVersion != _quoteRequestVersion) return;
    if (services.isEmpty) {
      state = state.copyWith(
          quoting: false,
          quoteError: 'No ride services are available in this area.');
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
  final user = ref.watch(currentUserProvider);
  if (user == null) {
    yield null;
    return;
  }
  final repo = ref.watch(riderRepositoryProvider);
  yield await repo.fetchCurrentBooking();

  final controller = StreamController<void>();
  final subscription = repo.bookingChanges().listen(
        (_) => controller.add(null),
        onError: (_) {},
      );
  final timer = Timer.periodic(
    const Duration(seconds: 15),
    (_) => controller.add(null),
  );

  ref.onDispose(() {
    timer.cancel();
    subscription.cancel();
    controller.close();
  });

  await for (final _ in controller.stream) {
    try {
      yield await repo.fetchCurrentBooking();
    } catch (_) {
      // Keep the last known state while offline.
    }
  }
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
final dismissedBookingProvider = StateProvider<Set<String>>(
  (ref) => <String>{},
);
