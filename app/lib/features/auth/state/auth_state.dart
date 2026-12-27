import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/notification_service.dart';
import '../../../core/models/profile.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../data/auth_repository.dart';
import '../../driver/state/driver_state.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    ref.watch(supabaseProvider),
    pushNotifications: ref.watch(pushNotificationProvider),
    stopDriverLocation: () => ref.read(driverLocationPumpProvider).stop(),
  );
});

class SessionInfo {
  const SessionInfo({
    required this.user,
    required this.profile,
    required this.roles,
  });

  final User user;
  final Profile profile;
  final List<String> roles;

  bool get isAdmin => roles.contains('admin') || roles.contains('super_admin');
  bool get isSuperAdmin => roles.contains('super_admin');
  bool get isDriver => roles.contains('driver');

  /// Admin console wins over the driver experience when a user holds both.
  String get home => isAdmin ? '/admin' : (isDriver ? '/driver' : '/rider');
}

/// Resolves the signed-in user, their profile and their roles. Returns null when
/// signed out. Rebuilds whenever the auth stream emits.
final sessionProvider = FutureProvider<SessionInfo?>((ref) async {
  ref.watch(authStateProvider);
  final repo = ref.watch(authRepositoryProvider);
  final user = repo.user;
  if (user == null) return null;

  final profile = await repo.fetchProfile() ?? Profile.fromAuthUser(user);
  final roles = await repo.fetchRoles();
  return SessionInfo(user: user, profile: profile, roles: roles);
});

final isAdminProvider = Provider<bool>((ref) {
  return ref.watch(sessionProvider).valueOrNull?.isAdmin ?? false;
});
