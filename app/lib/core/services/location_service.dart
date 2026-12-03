import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config/app_config.dart';

/// GPS access with graceful degradation. Callers always receive a usable
/// coordinate: if permission is denied or the platform has no location support,
/// the configured market centre is returned and `isApproximate` is true.
class LocationFix {
  const LocationFix(this.point, {this.isApproximate = false, this.accuracyM});

  final LatLng point;
  final bool isApproximate;
  final double? accuracyM;
}

class LocationService {
  static const LatLng _fallback =
      LatLng(AppConfig.defaultLat, AppConfig.defaultLng);

  Future<LocationFix> current({bool highAccuracy = true}) async {
    if (kIsWeb) {
      // Browser geolocation is available, but avoid blocking on a prompt that
      // may never be answered.
      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(
            accuracy:
                highAccuracy ? LocationAccuracy.high : LocationAccuracy.medium,
            timeLimit: const Duration(seconds: 12),
          ),
        );
        return LocationFix(
          LatLng(position.latitude, position.longitude),
          accuracyM: position.accuracy,
        );
      } catch (_) {
        return LocationFix(_fallback, isApproximate: true);
      }
    }

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return LocationFix(_fallback, isApproximate: true);
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return LocationFix(_fallback, isApproximate: true);
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy:
              highAccuracy ? LocationAccuracy.high : LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 15),
        ),
      );
      return LocationFix(
        LatLng(position.latitude, position.longitude),
        accuracyM: position.accuracy,
      );
    } catch (_) {
      return LocationFix(_fallback, isApproximate: true);
    }
  }

  /// Continuous fixes for driver mode. Emits nothing if permission is missing.
  Stream<LatLng> stream({int distanceFilterM = 15}) {
    return Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterM,
      ),
    ).map((p) => LatLng(p.latitude, p.longitude));
  }

  Future<bool> ensurePermission() async {
    if (kIsWeb) return true;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        final result = await Geolocator.requestPermission();
        return result == LocationPermission.always ||
            result == LocationPermission.whileInUse;
      }
      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }
}

final locationServiceProvider = Provider<LocationService>((ref) {
  return LocationService();
});

final currentLocationProvider = FutureProvider<LocationFix>((ref) {
  return ref.watch(locationServiceProvider).current();
});
