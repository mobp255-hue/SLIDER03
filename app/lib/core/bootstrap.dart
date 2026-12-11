import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../firebase_options.dart';
import 'app.dart';
import 'config/app_config.dart';
import 'services/notification_service.dart';

bool _supabaseInitialised = false;
bool _firebaseInitialised = false;

Future<void> _initialiseFirebase() async {
  if (_firebaseInitialised) return;

  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }

    FirebaseMessaging.onBackgroundMessage(
      slideFirebaseMessagingBackgroundHandler,
    );

    _firebaseInitialised = true;
  } catch (error) {
    print('SLIDE Firebase initialisation unavailable: $error');
  }
}

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  await _initialiseFirebase();
  await AppConfig.loadOverrides();

  if (AppConfig.isConfigured && !_supabaseInitialised) {
    await Supabase.initialize(
      url: AppConfig.url,
      publishableKey: AppConfig.anonKey,
    );
    _supabaseInitialised = true;
  }

  runApp(const ProviderScope(child: SlideApp()));
}
