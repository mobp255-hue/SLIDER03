import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:slide/core/models/catalogue.dart';
import 'package:slide/core/services/notification_service.dart';
import 'package:slide/features/rider/state/rider_home_controller.dart';

void main() {
  test('offer taps open the dashboard and untrusted routes stay in the inbox',
      () {
    expect(notificationRoute('driver_offer'), '/driver');
    expect(notificationRoute('/admin'), '/notifications');
    expect(notificationRoute(null), '/notifications');
  });
  final now = DateTime.utc(2026, 12, 31);
  test('Realtime and FCM share a single alert per assignment', () {
    final gate = OfferAlertGate();
    final deadline = now.add(const Duration(seconds: 30));
    expect(gate.allow('a', deadline, now), isTrue);
    expect(gate.allow('a', deadline, now), isFalse);
    expect(gate.allow('b', deadline, now), isTrue);
    expect(gate.allow('a', deadline, deadline), isFalse);
    expect(gate.allow('', deadline, now), isFalse);
  });
  test('rider catalogue follows pickup and ignores inactive markets', () {
    ServiceArea area(String name, double latitude, bool active) => ServiceArea(
        id: name,
        code: name,
        name: name,
        city: name,
        countryCode: 'ZW',
        currencyCode: 'USD',
        centreLat: latitude,
        centreLng: 30,
        isActive: active);
    final markets = [
      area('far', -22, true),
      area('inactive', -20, false),
      area('local', -20.1, true)
    ];
    expect(nearestMarket(markets, const LatLng(-20, 30))?.id, 'local');
    expect(nearestMarket(markets, const LatLng(-22, 30))?.id, 'far');
    expect(nearestMarket([], const LatLng(-22, 30)), isNull);
  });
}
