import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/profile.dart';
import '../../../core/utils/failures.dart';

class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient _client;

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

  /// Starts Google OAuth. Native apps return through the registered app link;
  /// web returns to the current origin after the Supabase OAuth round trip.
  Future<void> signInWithGoogle() async {
    try {
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : 'com.slide.slide://login-callback/',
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
        emailRedirectTo: 'com.slide.slide://login-callback/',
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
        emailRedirectTo: 'com.slide.slide://login-callback/',
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> updatePassword(String password) async {
    try {
      await _client.auth.updateUser(UserAttributes(password: password));
      await _client.auth.signOut();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> resetPassword(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: 'com.slide.slide://login-callback/',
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
      await _client.rpc<void>('request_account_deletion');
      await _client.auth.signOut();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }
}
