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

  /// Continuous fixes for driver mode. Android uses a foreground location
  /// service with a persistent notification so updates can continue while the
  /// driver app is backgrounded. The stream is cancelled when the driver goes
  /// offline.
  Stream<LatLng> stream({int distanceFilterM = 15}) {
    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterM,
        intervalDuration: const Duration(seconds: 12),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'SLIDE driver is online',
          notificationText:
              'Your location is shared with riders while you are online.',
          notificationChannelName: 'Driver location',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      settings = AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: distanceFilterM,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    } else {
      settings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterM,
      );
    }

    return Geolocator.getPositionStream(locationSettings: settings)
        .map((p) => LatLng(p.latitude, p.longitude));
  }

  /// Nearest-driver matching needs precise rather than city-block location.
  Future<bool> ensurePrecisePermission() async {
    if (!await ensurePermission()) return false;
    if (kIsWeb) return true;
    try {
      final accuracy = await Geolocator.getLocationAccuracy();
      return accuracy == LocationAccuracyStatus.precise;
    } catch (_) {
      return true;
    }
  }

  /// Drivers need an OS permission that supports ongoing location while online.
  /// Android starts its foreground service while the app is visible. iOS
  /// background navigation requires the user to grant Always location access.
  Future<bool> ensureDriverTrackingPermission() async {
    if (!await ensurePrecisePermission()) return false;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.always;
    }
    return true;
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
