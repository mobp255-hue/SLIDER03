import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:slide/core/services/location_service.dart';
import 'package:slide/features/driver/state/driver_state.dart';

class FakeLocationService extends LocationService {
  final fix = Completer<LocationFix>();
  final points = StreamController<LatLng>.broadcast();

  @override
  Future<LocationFix> current({bool highAccuracy = true}) => fix.future;

  @override
  Stream<LatLng> stream({int distanceFilterM = 15}) => points.stream;
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  const point = LatLng(-22.2167, 30);

  test('heartbeat and live location are sent while the driver is online',
      () async {
    final service = FakeLocationService();
    final sent = <LatLng>[];
    final pump = DriverLocationPump(
      service: service,
      isCurrentSession: () => true,
      publish: (point) async => sent.add(point),
    );
    addTearDown(() async {
      pump.stop();
      await service.points.close();
    });
    pump.start();
    service.fix.complete(const LocationFix(point));
    await flush();
    service.points.add(point);
    await flush();
    expect(sent, [point, point]);
  });

  test('stopping the pump discards a late GPS result', () async {
    final service = FakeLocationService();
    final sent = <LatLng>[];
    final pump = DriverLocationPump(
      service: service,
      isCurrentSession: () => true,
      publish: (point) async => sent.add(point),
    );
    addTearDown(() async {
      pump.stop();
      await service.points.close();
    });
    pump.start();
    pump.stop();
    service.fix.complete(const LocationFix(point));
    service.points.add(point);
    await flush();
    expect(sent, isEmpty);
  });

  test('account switch prevents both pending and streamed GPS publication',
      () async {
    final service = FakeLocationService();
    final sent = <LatLng>[];
    var sessionCurrent = true;
    final pump = DriverLocationPump(
      service: service,
      isCurrentSession: () => sessionCurrent,
      publish: (point) async => sent.add(point),
    );
    addTearDown(() async {
      pump.stop();
      await service.points.close();
    });
    pump.start();
    sessionCurrent = false;
    service.fix.complete(const LocationFix(point));
    service.points.add(point);
    await flush();
    expect(sent, isEmpty);
  });

  test('an approximate fallback is not sent and stream errors are recoverable',
      () async {
    final service = FakeLocationService();
    final sent = <LatLng>[];
    final pump = DriverLocationPump(
      service: service,
      isCurrentSession: () => true,
      publish: (point) async => sent.add(point),
    );
    addTearDown(() async {
      pump.stop();
      await service.points.close();
    });
    pump.start();
    service.fix.complete(const LocationFix(point, isApproximate: true));
    service.points.addError(StateError('GPS interrupted'));
    await flush();
    expect(sent, isEmpty);
    service.points.add(point);
    await flush();
    expect(sent, [point]);
  });
}
