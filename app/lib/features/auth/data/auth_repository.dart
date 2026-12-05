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
      // When email confirmation is enabled, no session is returned yet.
      return response.session != null;
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  /// Requests a Supabase-managed phone-change OTP for the signed-in user.
  /// Supabase Auth generates and verifies the code; the Send SMS Hook delivers it.
  Future<String> requestPhoneVerification(String phone) async {
    final normalized = _normalizePhone(phone);
    try {
      if (_client.auth.currentUser == null) {
        throw const AppFailure('Please sign in again.', code: 'AUTH_REQUIRED');
      }
      await _client.auth.updateUser(UserAttributes(phone: normalized));
      return normalized;
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  /// Verifies a phone-change OTP and only then stores the number in the profile.
  Future<void> verifyPhoneChange({
    required String phone,
    required String token,
  }) async {
    final normalized = _normalizePhone(phone);
    try {
      final response = await _client.auth.verifyOTP(
        phone: normalized,
        token: token.trim(),
        type: OtpType.phoneChange,
      );
      final verifiedUser = response.user;
      if (verifiedUser == null || verifiedUser.phone != normalized) {
        throw const AppFailure(
          'The phone number could not be verified. Please try again.',
          code: 'PHONE_VERIFICATION_FAILED',
        );
      }
      await _client
          .from('profiles')
          .update({'phone': normalized})
          .eq('id', verifiedUser.id);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  String _normalizePhone(String input) {
    var phone = input.trim().replaceAll(RegExp(r'[\\s()\\-]'), '');
    if (phone.startsWith('0')) {
      phone = '+263${phone.substring(1)}';
    } else if (phone.startsWith('263')) {
      phone = '+$phone';
    }
    if (!RegExp(r'^\\+[1-9]\\d{7,14}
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
    if (user == null)
      throw const AppFailure('Please sign in again.', code: 'AUTH_REQUIRED');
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
).hasMatch(phone)) {
      throw const AppFailure(
        'Enter a valid phone number in international format, e.g. +263771234567.',
        code: 'INVALID_PHONE',
      );
    }
    return phone;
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
    if (user == null)
      throw const AppFailure('Please sign in again.', code: 'AUTH_REQUIRED');
    try {
      final row = await _client
          .from('profiles')
          .update({
            'full_name': fullName.trim(),
            'phone': phone?.trim(),
            'avatar_url': avatarUrl,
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
