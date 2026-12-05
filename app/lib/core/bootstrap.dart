import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config/app_config.dart';

bool _supabaseInitialised = false;

/// Boots configuration, initialises Supabase when credentials are available and
/// starts the app. Called from `main()` and again after the setup screen saves
/// credentials.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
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
