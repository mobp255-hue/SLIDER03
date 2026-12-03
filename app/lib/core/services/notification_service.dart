import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Push-notification boundary.
///
/// In-app notifications are delivered through Supabase Realtime today. Firebase
/// Cloud Messaging requires a Firebase project plus `google-services.json` /
/// `GoogleService-Info.plist`, so the production push channel is deliberately
/// disabled until those credentials exist. The interface is defined here so the
/// rest of the app does not change when FCM is enabled.
abstract interface class PushNotificationService {
  bool get isConfigured;

  /// Returns the device token, or null when push is not configured.
  Future<String?> registerDevice();

  Future<void> unregisterDevice();
}

class DisabledPushNotificationService implements PushNotificationService {
  const DisabledPushNotificationService();

  @override
  bool get isConfigured => false;

  @override
  Future<String?> registerDevice() async => null;

  @override
  Future<void> unregisterDevice() async {}
}

final pushNotificationProvider = Provider<PushNotificationService>((ref) {
  // Swap this implementation for an FCM-backed one once Firebase is configured.
  return const DisabledPushNotificationService();
});
