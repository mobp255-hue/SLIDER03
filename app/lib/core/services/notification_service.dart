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

const _channel = AndroidNotificationChannel(
  'slide_ride_updates',
  'SLIDE ride updates',
  description: 'Booking, driver and trip updates.',
  importance: Importance.high,
);

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

final StreamController<void> _notificationTapController =
    StreamController<void>.broadcast();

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

    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen((_) {
      _notificationTapController.add(null);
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

  Future<void> _initialiseLocalNotifications() async {
    if (_localNotificationsInitialised) return;

    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (_) {
        _notificationTapController.add(null);
      },
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);

    _localNotificationsInitialised = true;
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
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
          icon: '@mipmap/ic_launcher',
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
      _notificationTapController.add(null);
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

final notificationTapEventsProvider = StreamProvider<void>((ref) {
  return _notificationTapController.stream;
});
