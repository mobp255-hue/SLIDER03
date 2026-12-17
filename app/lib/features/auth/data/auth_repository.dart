import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/profile.dart';
import '../../../core/utils/failures.dart';

class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient _client;
  static bool _googleSignInInitialized = false;
  static const List<String> _googleScopes = ['email', 'profile'];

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

  /// Android uses Google's native account picker and sends its ID/access
  /// tokens directly to Supabase. Web and other platforms retain the existing
  /// browser OAuth flow.
  Future<void> signInWithGoogle() async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final webClientId = AppConfig.googleWebClientId.trim();
        if (webClientId.isEmpty) {
          throw const AppFailure(
            'Google sign-in is not configured in this Android build. '
            'Add GOOGLE_WEB_CLIENT_ID to the build configuration.',
            code: 'GOOGLE_NOT_CONFIGURED',
          );
        }

        final googleSignIn = GoogleSignIn.instance;
        if (!_googleSignInInitialized) {
          await googleSignIn.initialize(serverClientId: webClientId);
          _googleSignInInitialized = true;
        }

        final googleUser = await googleSignIn.authenticate();
        final authorization =
            await googleUser.authorizationClient.authorizationForScopes(
              _googleScopes,
            ) ??
            await googleUser.authorizationClient.authorizeScopes(_googleScopes);
        final idToken = googleUser.authentication.idToken;

        if (idToken == null || idToken.isEmpty) {
          throw const AuthException(
            'Google did not return an ID token. Check the Web OAuth client configuration.',
          );
        }

        await _client.auth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: idToken,
          accessToken: authorization.accessToken,
        );
        return;
      }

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
      final row =
          await _client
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
    final rows = await _client
        .from('user_roles')
        .select('role')
        .eq('user_id', user.id);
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
