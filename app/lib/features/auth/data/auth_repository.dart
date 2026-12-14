import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/profile.dart';
import '../../../core/utils/failures.dart';

import '../../../core/services/notification_service.dart';

class AuthRepository {
  AuthRepository(
    this._client, {
    PushNotificationService? pushNotifications,
  }) : _pushNotifications = pushNotifications;

  final PushNotificationService? _pushNotifications;

  final SupabaseClient _client;

  // Native Android/iOS signup uses Supabase's configured Site URL. This avoids
  // rejecting registration when the custom app URI has not been added to the
  // Supabase Auth redirect allow-list. Web keeps its explicit Pages route.
  String? get _signupRedirectTo {
    if (kIsWeb) return 'https://mobp255-hue.github.io/SLIDER03/login';
    return null;
  }

  // GoRouter uses path-based URLs on Flutter web. GitHub Pages serves the app
  // from /SLIDER03/, so the recovery callback must target the route path,
  // not a hash fragment (which would leave GoRouter on the home route).
  String get _passwordRedirectTo {
    if (kIsWeb) {
      return 'https://mobp255-hue.github.io/SLIDER03/update-password';
    }
    return 'com.slide.slide://login-callback/update-password';
  }

  Future<void> _unregisterPushDevice() async {
    try {
      await _pushNotifications?.unregisterDevice();
    } catch (_) {
      // Push cleanup must never prevent account sign-out.
    }
  }

  Session? get session => _client.auth.currentSession;
  User? get user => _client.auth.currentUser;
  bool get isSignedIn => session != null;

  Stream<AuthState> get onAuthStateChange => _client.auth.onAuthStateChange;

  Future<void> signIn({required String email, required String password}) async {
    try {
      await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: _signupRedirectTo,
        data: {
          'full_name': fullName.trim(),
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        },
      );
      // Email confirmation remains the first registration step.
      return response.session != null;
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  /// Requests another signup confirmation email for an unconfirmed account.
  /// Supabase still enforces its configured email rate limits and SMTP sender.
  Future<void> resendSignupConfirmation(String email) async {
    try {
      await _client.auth.resend(
        type: OtpType.signup,
        email: email.trim(),
        emailRedirectTo: _signupRedirectTo,
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> updatePassword(String password) async {
    // Supabase only permits updateUser when the reset link has established an
    // authenticated recovery session on this device.
    if (_client.auth.currentSession == null ||
        _client.auth.currentUser == null) {
      throw const AppFailure(
        'Your password reset session is missing. Request a new reset link and '
        'open it on the same device where you requested it.',
        code: 'PASSWORD_RECOVERY_SESSION_MISSING',
      );
    }
    try {
      // Keep the recovery session alive after the password is changed.
      // Signing out here can race Supabase's userUpdated event and make a
      // successful password change look like a failed reset in the UI.
      await _client.auth.updateUser(UserAttributes(password: password));
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> signOut() async {
    try {
      await _unregisterPushDevice();
      await _client.auth.signOut();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> resetPassword(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: _passwordRedirectTo,
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<Profile?> fetchProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    final row =
        await _client.from('profiles').select().eq('id', user.id).maybeSingle();
    if (row == null) return Profile.fromAuthUser(user);
    return Profile.fromJson(row);
  }

  Future<Profile> updateProfile({
    required String fullName,
    String? phone,
    String? avatarUrl,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const AppFailure('Please sign in again.', code: 'AUTH_REQUIRED');
    }
    try {
      final row = await _client
          .from('profiles')
          .update({
            'full_name': fullName.trim(),
            if (phone != null) 'phone': phone.trim(),
            if (avatarUrl != null) 'avatar_url': avatarUrl,
          })
          .eq('id', user.id)
          .select()
          .single();
      return Profile.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<String>> fetchRoles() async {
    final user = _client.auth.currentUser;
    if (user == null) return const [];
    final rows =
        await _client.from('user_roles').select('role').eq('user_id', user.id);
    return rows
        .map((r) => (r['role'] as String?) ?? '')
        .where((r) => r.isNotEmpty)
        .toList();
  }

  /// Soft-deletes the account and revokes the session. Administrators retain a
  /// tombstone for financial and legal records.
  Future<void> requestAccountDeletion() async {
    try {
      await _unregisterPushDevice();
      await _client.rpc<void>('request_account_deletion');
      await _client.auth.signOut();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }
}
