import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

/// The single Supabase client. It is initialised in `main()`; reading this
/// provider before initialisation throws, which is why the app gates on
/// [AppConfig.isConfigured] first.
final supabaseProvider = Provider<SupabaseClient>((ref) {
  if (!AppConfig.isConfigured) {
    throw StateError('Supabase is not configured');
  }
  return Supabase.instance.client;
});

/// Current auth state as a stream, so the router can react to sign-in/out.
final authStateProvider = StreamProvider<AuthState>((ref) {
  if (!AppConfig.isConfigured) return const Stream.empty();
  return ref.watch(supabaseProvider).auth.onAuthStateChange;
});

final currentUserProvider = Provider<User?>((ref) {
  if (!AppConfig.isConfigured) return null;
  // Depend on the auth stream so this rebuilds after sign-in/out.
  ref.watch(authStateProvider);
  return ref.watch(supabaseProvider).auth.currentUser;
});
