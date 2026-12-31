import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../firebase_options.dart';
import '../config/app_config.dart';
import '../supabase/supabase_providers.dart';

const _offers = AndroidNotificationChannel(
  'slide_driver_offers',
  'SLIDE driver offers',
  description: 'Time-sensitive ride requests',
  importance: Importance.max,
  playSound: true,
  enableVibration: true,
);

class OfferAlertGate {
  final Map<String, DateTime> _seen = {};
  bool allow(String id, DateTime deadline, DateTime now) {
    _seen.removeWhere((_, expiry) => !expiry.isAfter(now));
    if (id.isEmpty || !deadline.isAfter(now) || _seen.containsKey(id)) {
      return false;
    }
    _seen[id] = deadline;
    return true;
  }
}

final _gate = OfferAlertGate();

Future<void> alertDriver(String id, DateTime deadline) async {
  if (kIsWeb ||
      ![TargetPlatform.android, TargetPlatform.iOS]
          .contains(defaultTargetPlatform)) {
    return;
  }
  final now = DateTime.now();
  if (!_gate.allow(id, deadline, now)) return;
  try {
    await FirebasePushNotificationService._initialiseLocalNotifications();
    final lifetime = deadline.difference(DateTime.now()).inMilliseconds;
    if (lifetime <= 0) return;
    await _localNotifications.show(
        id: id.hashCode,
        title: 'New ride request',
        body: 'Open SLIDE to review the pickup and fare.',
        notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
                'slide_driver_offers', 'SLIDE driver offers',
                importance: Importance.max,
                priority: Priority.high,
                playSound: true,
                enableVibration: true,
                icon: 'ic_stat_slide',
                tag: id,
                timeoutAfter: lifetime),
            iOS: const DarwinNotificationDetails(
                presentSound: true, presentAlert: true)),
        payload: 'driver_offer');
  } catch (_) {
    debugPrint('Driver alerts unavailable. Check notification permission.');
  }
}

const _channel = AndroidNotificationChannel(
  'slide_ride_updates',
  'SLIDE ride updates',
  description: 'Booking, driver and trip updates.',
  importance: Importance.high,
);

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

final StreamController<String> _notificationTapController =
    StreamController<String>.broadcast();

bool _localNotificationsInitialised = false;

@pragma('vm:entry-point')
Future<void> slideFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
}

abstract interface class PushNotificationService {
  bool get isConfigured;

  Future<String?> registerDevice();

  Future<void> unregisterDevice();

  void dispose();
}

class DisabledPushNotificationService implements PushNotificationService {
  const DisabledPushNotificationService();

  @override
  bool get isConfigured => false;

  @override
  Future<String?> registerDevice() async => null;

  @override
  Future<void> unregisterDevice() async {}

  @override
  void dispose() {}
}

class FirebasePushNotificationService implements PushNotificationService {
  FirebasePushNotificationService(this._client) {
    _tokenSubscription =
        FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      unawaited(_saveToken(token));
    });

    _foregroundSubscription =
        FirebaseMessaging.onMessage.listen(_showForegroundNotification);

    _openedSubscription =
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _notificationTapController
          .add(notificationRoute(message.data['notification_type']));
    });
  }

  final SupabaseClient _client;

  late final StreamSubscription<String> _tokenSubscription;
  late final StreamSubscription<RemoteMessage> _foregroundSubscription;
  late final StreamSubscription<RemoteMessage> _openedSubscription;

  @override
  bool get isConfigured =>
      Firebase.apps.isNotEmpty &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  String? get _platform {
    if (defaultTargetPlatform == TargetPlatform.android) return 'android';
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'ios';
    return null;
  }

  static Future<void> _initialiseLocalNotifications() async {
    if (_localNotificationsInitialised) return;

    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_slide'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        _notificationTapController.add(notificationRoute(response.payload));
      },
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_offers);
    _localNotificationsInitialised = true;
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    if (message.data['notification_type'] == 'driver_offer') {
      final id = message.data['assignment_id'];
      final deadline =
          DateTime.tryParse(message.data['expires_at']?.toString() ?? '');
      if (id is String && deadline != null) {
        await alertDriver(id, deadline);
        return;
      }
    }
    final notification = message.notification;
    if (notification == null) return;

    await _initialiseLocalNotifications();

    await _localNotifications.show(
      id: message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch,
      title: notification.title ?? 'SLIDE',
      body: notification.body ?? '',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'slide_ride_updates',
          'SLIDE ride updates',
          channelDescription: 'Booking, driver and trip updates.',
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_slide',
        ),
      ),
      payload: 'notifications',
    );
  }

  Future<void> _saveToken(String token) async {
    final user = _client.auth.currentUser;
    final platform = _platform;

    if (user == null || platform == null || token.isEmpty) return;

    await _client.from('user_device_tokens').upsert(
      {
        'user_id': user.id,
        'token': token,
        'platform': platform,
        'last_seen_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'user_id,token',
    );
  }

  @override
  Future<String?> registerDevice() async {
    if (!isConfigured || _client.auth.currentUser == null) return null;

    await _initialiseLocalNotifications();

    final permission = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    if (permission.authorizationStatus == AuthorizationStatus.denied) {
      return null;
    }

    final token = await FirebaseMessaging.instance.getToken();

    if (token != null) {
      await _saveToken(token);
    }

    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();

    if (initialMessage != null) {
      _notificationTapController
          .add(notificationRoute(initialMessage.data['notification_type']));
    }

    return token;
  }

  @override
  Future<void> unregisterDevice() async {
    final user = _client.auth.currentUser;
    if (user == null || !isConfigured) return;

    final token = await FirebaseMessaging.instance.getToken();

    if (token != null) {
      await _client
          .from('user_device_tokens')
          .delete()
          .eq('user_id', user.id)
          .eq('token', token);
    }

    await FirebaseMessaging.instance.deleteToken();
  }

  @override
  void dispose() {
    unawaited(_tokenSubscription.cancel());
    unawaited(_foregroundSubscription.cancel());
    unawaited(_openedSubscription.cancel());
  }
}

final pushNotificationProvider = Provider<PushNotificationService>((ref) {
  if (Firebase.apps.isEmpty || kIsWeb || !AppConfig.isConfigured) {
    return const DisabledPushNotificationService();
  }

  final service = FirebasePushNotificationService(
    ref.watch(supabaseProvider),
  );

  ref.onDispose(service.dispose);

  return service;
});

final pushNotificationLifecycleProvider = Provider<void>((ref) {
  if (!AppConfig.isConfigured || Firebase.apps.isEmpty) return;

  final client = ref.watch(supabaseProvider);
  final service = ref.watch(pushNotificationProvider);

  Future<void> registerIfSignedIn() async {
    if (client.auth.currentUser == null) return;

    try {
      await service.registerDevice();
    } catch (error) {
      debugPrint('SLIDE push registration failed: $error');
    }
  }

  unawaited(registerIfSignedIn());

  final subscription = client.auth.onAuthStateChange.listen((state) {
    if (state.event == AuthChangeEvent.signedIn ||
        state.event == AuthChangeEvent.initialSession) {
      unawaited(registerIfSignedIn());
    }
  });

  ref.onDispose(subscription.cancel);
});

// Only fixed internal routes can be opened by a push payload.
String notificationRoute(Object? type) =>
    type == 'driver_offer' ? '/driver' : '/notifications';

final notificationTapEventsProvider = StreamProvider<String>((ref) {
  return _notificationTapController.stream;
});
