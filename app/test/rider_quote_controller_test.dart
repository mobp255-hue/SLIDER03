import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:slide/core/models/booking.dart';
import 'package:slide/core/models/catalogue.dart';
import 'package:slide/core/models/enums.dart';
import 'package:slide/core/supabase/supabase_providers.dart';
import 'package:slide/features/rider/data/rider_repository.dart';
import 'package:slide/features/rider/state/rider_home_controller.dart';

import 'service_coverage_test.dart' show area;

class FakeRiderRepository implements RiderRepository {
  final calls = <String>[];
  @override
  Future<FareQuote> quote({
    required String serviceId,
    required LatLng pickup,
    required LatLng dropoff,
    String? pickupAddress,
    String? dropoffAddress,
    required int passengerCount,
    required String currencyCode,
  }) async {
    calls.add(serviceId);
    return FareQuote(
      id: serviceId,
      serviceId: serviceId,
      serviceAreaId: serviceId,
      pricingRuleId: 'test-rule',
      pickupLat: pickup.latitude,
      pickupLng: pickup.longitude,
      dropoffLat: dropoff.latitude,
      dropoffLng: dropoff.longitude,
      distanceKm: 5,
      durationMin: 10,
      baseFare: 2,
      distanceFare: 3,
      timeFare: 0,
      totalFare: 5,
      currencyCode: currencyCode,
      passengerCount: passengerCount,
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SlideService testService(String id) => SlideService(
      id: id,
      serviceAreaId: id,
      code: id,
      name: id,
      category: ServiceCategory.solo,
      maxPassengers: 4,
      isShared: false,
      isActive: true,
      sortOrder: 0,
    );

Future<void> flush() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  const beitbridge = LatLng(-22.2167, 30);
  const masvingo = LatLng(-20.0744, 30.8328);
  final coverage = ServiceCoverage(
    [area('beitbridge', beitbridge), area('masvingo', masvingo)],
    const [
      ServiceZone(areaId: 'beitbridge', centre: beitbridge, radiusKm: 10),
      ServiceZone(areaId: 'masvingo', centre: masvingo, radiusKm: 10),
    ],
  );

  test(
    'first destination waits for coverage then asks correct city service',
    () async {
      final repository = FakeRiderRepository();
      final pending = Completer<ServiceCoverage>();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          riderRepositoryProvider.overrideWithValue(repository),
          serviceCoverageProvider.overrideWith((ref) => pending.future),
          servicesForAreaProvider.overrideWith(
            (ref, id) async => [testService(id)],
          ),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(riderHomeProvider.notifier);
      controller.setPickup(masvingo);
      controller.setDropoff(const LatLng(-20.08, 30.84));
      expect(container.read(riderHomeProvider).quoting, isTrue);
      expect(repository.calls, isEmpty);
      pending.complete(coverage);
      await flush();
      expect(repository.calls, ['masvingo']);
      expect(
        container.read(riderHomeProvider).selectedQuote?.serviceId,
        'masvingo',
      );
      expect(container.read(riderHomeProvider).quoting, isFalse);
    },
  );

  test(
    'changing pickup clears old quotes and out-of-area requests stop',
    () async {
      final repository = FakeRiderRepository();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          riderRepositoryProvider.overrideWithValue(repository),
          serviceCoverageProvider.overrideWith((ref) async => coverage),
          servicesForAreaProvider.overrideWith(
            (ref, id) async => [testService(id)],
          ),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(riderHomeProvider.notifier);
      controller.setPickup(beitbridge);
      controller.setDropoff(const LatLng(-22.21, 30.01));
      await flush();
      expect(
        container.read(riderHomeProvider).selectedQuote?.serviceId,
        'beitbridge',
      );
      controller.setPickup(const LatLng(-17.82, 31.03));
      expect(container.read(riderHomeProvider).selectedQuote, isNull);
      await flush();
      final state = container.read(riderHomeProvider);
      expect(state.quoting, isFalse);
      expect(state.quoteError, contains('outside'));
      expect(repository.calls, ['beitbridge']);
    },
  );
}
