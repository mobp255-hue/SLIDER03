import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:slide/core/models/catalogue.dart';

ServiceArea area(String id, LatLng point, {bool active = true}) => ServiceArea(
      id: id,
      code: id,
      name: id,
      city: id,
      countryCode: 'ZW',
      currencyCode: 'ZAR',
      centreLat: point.latitude,
      centreLng: point.longitude,
      isActive: active,
    );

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

  test('preserves Beitbridge and resolves Masvingo by its coverage zone', () {
    expect(coverage.areaFor(beitbridge)?.id, 'beitbridge');
    expect(coverage.areaFor(masvingo)?.id, 'masvingo');
  });

  test('outside coverage and inactive parent areas do not match', () {
    expect(coverage.areaFor(const LatLng(-17.8252, 31.0335)), isNull);
    expect(
      ServiceCoverage([
        area('masvingo', masvingo, active: false),
      ], coverage.zones)
          .areaFor(masvingo),
      isNull,
    );
    expect(ServiceCoverage(coverage.areas, const []).areaFor(masvingo), isNull);
  });

  test('overlapping zones choose the nearest enabled centre', () {
    const other = LatLng(-20.08, 30.84);
    final overlapping = ServiceCoverage(
      [area('masvingo', masvingo), area('other', other)],
      const [
        ServiceZone(areaId: 'masvingo', centre: masvingo, radiusKm: 10),
        ServiceZone(areaId: 'other', centre: other, radiusKm: 10),
      ],
    );
    expect(overlapping.areaFor(other)?.id, 'other');
  });
}
