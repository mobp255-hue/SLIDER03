import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/profile.dart';
import '../../../core/utils/failures.dart';

import '../../../core/services/notification_service.dart';

class AuthRepository {
  AuthRepository(
    this._client, {
    PushNotificationService? pushNotifications,
    void Function()? stopDriverLocation,
  })  : _pushNotifications = pushNotifications,
        _stopDriverLocation = stopDriverLocation;

  final PushNotificationService? _pushNotifications;
  final void Function()? _stopDriverLocation;

  final SupabaseClient _client;
  static bool _googleSignInInitialized = false;
  static const List<String> _googleScopes = ['email', 'profile'];

  // Native Android/iOS signup uses Supabase's configured Site URL. This avoids
  // rejecting registration when the custom app URI has not been added to the
  // Supabase Auth redirect allow-list. Web keeps its explicit Pages route.
  String? get _signupRedirectTo {
    if (kIsWeb) return AppConfig.webUrl('login').toString();
    return null;
  }

  // GoRouter uses path-based URLs on Flutter web. GitHub Pages serves the app
  // from /SLIDER03/, so the recovery callback must target the route path,
  // not a hash fragment (which would leave GoRouter on the home route).
  String get _passwordRedirectTo {
    if (kIsWeb) {
      return AppConfig.webUrl('update-password').toString();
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
        final authorization = await googleUser.authorizationClient
                .authorizationForScopes(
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
        redirectTo: kIsWeb
            ? AppConfig.webUrl('login').toString()
            : 'com.slide.slide://login-callback/',
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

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
      _stopDriverLocation?.call();
      // Best effort: stop advertising this driver before revoking the session.
      // Riders without a driver profile get a harmless missing-profile error.
      try {
        await _client.rpc<void>('set_driver_online',
            params: {'p_online': false}).timeout(const Duration(seconds: 3));
      } catch (_) {
        // Never keep a user signed in just because a presence write failed.
      }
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
      _stopDriverLocation?.call();
      await _client.auth.signOut();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }
}
