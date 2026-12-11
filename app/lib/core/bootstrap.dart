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
    // Firebase push is optional for app startup; auth and rides remain usable.
    debugPrint('SLIDE Firebase initialisation unavailable: $error');
  }
}

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  await _initialiseFirebase();

  // Do not launch a customer-facing configuration form. Production builds
  // receive these values from protected GitHub Actions secrets.
  if (!AppConfig.isConfigured) {
    runApp(const _MissingBuildConfigurationApp());
    return;
  }

  if (!_supabaseInitialised) {
    await Supabase.initialize(
      url: AppConfig.url,
      publishableKey: AppConfig.anonKey,
    );
    _supabaseInitialised = true;
  }

  runApp(const ProviderScope(child: SlideApp()));
}

class _MissingBuildConfigurationApp extends StatelessWidget {
  const _MissingBuildConfigurationApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SLIDE',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off, size: 48),
                    const SizedBox(height: 18),
                    Text(
                      'SLIDE is temporarily unavailable',
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Please install the latest version of SLIDE or try again '
                      'later. If the problem continues, contact SLIDE support.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
