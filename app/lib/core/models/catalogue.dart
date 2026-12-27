import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'enums.dart';

class ServiceArea {
  const ServiceArea({
    required this.id,
    required this.code,
    required this.name,
    required this.city,
    required this.countryCode,
    required this.currencyCode,
    required this.centreLat,
    required this.centreLng,
    required this.isActive,
    this.launchDate,
  });

  final String id;
  final String code;
  final String name;
  final String city;
  final String countryCode;
  final String currencyCode;
  final double centreLat;
  final double centreLng;
  final bool isActive;
  final DateTime? launchDate;

  factory ServiceArea.fromJson(Map<String, dynamic> json) => ServiceArea(
        id: json['id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        city: (json['city'] as String?) ?? '',
        countryCode: (json['country_code'] as String?) ?? 'ZW',
        currencyCode: (json['currency_code'] as String?) ?? 'ZAR',
        centreLat: (json['centre_lat'] as num?)?.toDouble() ?? 0,
        centreLng: (json['centre_lng'] as num?)?.toDouble() ?? 0,
        isActive: (json['is_active'] as bool?) ?? false,
        launchDate: DateTime.tryParse((json['launch_date'] as String?) ?? ''),
      );
}

/// An enabled circular coverage zone. Matching here is only a presentation
/// aid; the booking RPC still validates both endpoints and prices each fare.
class ServiceZone {
  const ServiceZone({
    required this.areaId,
    required this.centre,
    required this.radiusKm,
  });

  final String areaId;
  final LatLng centre;
  final double radiusKm;

  factory ServiceZone.fromJson(Map<String, dynamic> json) => ServiceZone(
        areaId: json['service_area_id'] as String,
        centre: LatLng(
          (json['centre_lat'] as num).toDouble(),
          (json['centre_lng'] as num).toDouble(),
        ),
        radiusKm: (json['radius_km'] as num).toDouble(),
      );

  double distanceKm(LatLng point) {
    double radians(double degrees) => degrees * math.pi / 180;
    final dLat = radians(centre.latitude - point.latitude);
    final dLng = radians(centre.longitude - point.longitude);
    final h = math.pow(math.sin(dLat / 2), 2) +
        math.cos(radians(point.latitude)) *
            math.cos(radians(centre.latitude)) *
            math.pow(math.sin(dLng / 2), 2);
    // Same spherical radius as is_service_area_point_covered on the server.
    return 6371 * 2 * math.asin(math.min(1.0, math.sqrt(h)));
  }
}

class ServiceCoverage {
  const ServiceCoverage(this.areas, this.zones);

  final List<ServiceArea> areas;
  final List<ServiceZone> zones;

  /// Pick the closest matching zone, not the oldest configured city. No area
  /// is returned outside enabled coverage or when its parent is inactive.
  ServiceArea? areaFor(LatLng point) {
    ServiceArea? closest;
    var bestDistance = double.infinity;
    for (final area in areas) {
      if (!area.isActive) continue;
      for (final zone in zones.where((zone) => zone.areaId == area.id)) {
        final distance = zone.distanceKm(point);
        if (distance <= zone.radiusKm && distance < bestDistance) {
          bestDistance = distance;
          closest = area;
        }
      }
    }
    return closest;
  }
}

class SlideService {
  const SlideService({
    required this.id,
    required this.serviceAreaId,
    required this.code,
    required this.name,
    required this.category,
    required this.maxPassengers,
    required this.isShared,
    required this.isActive,
    required this.sortOrder,
    this.description,
    this.icon,
  });

  final String id;
  final String serviceAreaId;
  final String code;
  final String name;
  final ServiceCategory category;
  final int maxPassengers;
  final bool isShared;
  final bool isActive;
  final int sortOrder;
  final String? description;
  final String? icon;

  factory SlideService.fromJson(Map<String, dynamic> json) => SlideService(
        id: json['id'] as String,
        serviceAreaId: json['service_area_id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        category: ServiceCategory.fromWire(json['category'] as String?),
        maxPassengers: (json['max_passengers'] as num?)?.toInt() ?? 1,
        isShared: (json['is_shared'] as bool?) ?? false,
        isActive: (json['is_active'] as bool?) ?? true,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
        description: json['description'] as String?,
        icon: json['icon'] as String?,
      );
}

class PricingRule {
  const PricingRule({
    required this.id,
    required this.serviceId,
    required this.currencyCode,
    required this.baseFare,
    required this.perKmRate,
    required this.perMinuteRate,
    required this.minimumFare,
    this.maximumDistanceKm,
    this.effectiveFrom,
    this.effectiveTo,
    this.notes,
  });

  final String id;
  final String serviceId;
  final String currencyCode;
  final num baseFare;
  final num perKmRate;
  final num perMinuteRate;
  final num minimumFare;
  final num? maximumDistanceKm;
  final DateTime? effectiveFrom;
  final DateTime? effectiveTo;
  final String? notes;

  bool get isActive {
    final now = DateTime.now();
    final from = effectiveFrom ?? DateTime.fromMillisecondsSinceEpoch(0);
    final to = effectiveTo;
    return !now.isBefore(from) && (to == null || now.isBefore(to));
  }

  factory PricingRule.fromJson(Map<String, dynamic> json) => PricingRule(
        id: json['id'] as String,
        serviceId: json['service_id'] as String,
        currencyCode: (json['currency_code'] as String?) ?? 'ZAR',
        baseFare: (json['base_fare'] as num?) ?? 0,
        perKmRate: (json['per_km_rate'] as num?) ?? 0,
        perMinuteRate: (json['per_minute_rate'] as num?) ?? 0,
        minimumFare: (json['minimum_fare'] as num?) ?? 0,
        maximumDistanceKm: json['maximum_distance_km'] as num?,
        effectiveFrom:
            DateTime.tryParse((json['effective_from'] as String?) ?? ''),
        effectiveTo: DateTime.tryParse((json['effective_to'] as String?) ?? ''),
        notes: json['notes'] as String?,
      );
}

/// Client-side estimate only. The authoritative fare always comes from
/// `quote_fare` on the server; this is used to render the pricing table and
/// explain how a metered fare is built.
abstract final class FareMath {
  static num estimate({
    required num baseFare,
    required num perKmRate,
    required num perMinuteRate,
    required num minimumFare,
    required num distanceKm,
    required num durationMinutes,
  }) {
    final raw =
        baseFare + perKmRate * distanceKm + perMinuteRate * durationMinutes;
    final rounded = (raw * 100).round() / 100;
    return rounded < minimumFare ? minimumFare : rounded;
  }
}
