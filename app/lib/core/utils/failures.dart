import 'package:supabase_flutter/supabase_flutter.dart';

/// A user-facing failure with a stable code and a readable message.
class AppFailure implements Exception {
  const AppFailure(this.message, {this.code, this.cause});

  final String message;
  final String? code;
  final Object? cause;

  @override
  String toString() => 'AppFailure($code): $message';

  /// Maps backend and network errors to messages a rider or driver can act on.
  static AppFailure from(Object error) {
    if (error is AppFailure) return error;
    final raw = error.toString();

    if (error is AuthException) {
      final message = error.message.trim();
      final lower = message.toLowerCase();
      if (lower.contains('session missing') ||
          lower.contains('no current session') ||
          lower.contains('not authenticated')) {
        return AppFailure(
          'Your password reset session is missing. Request a new reset link '
          'and open it on the same device where you requested it.',
          code: 'PASSWORD_RECOVERY_SESSION_MISSING',
          cause: error,
        );
      }
      if (lower.contains('expired') ||
          lower.contains('invalid') ||
          lower.contains('otp') ||
          lower.contains('token')) {
        return AppFailure(
          'This password reset link is invalid or has expired. Request a new '
          'reset link and open the newest email.',
          code: 'PASSWORD_RECOVERY_LINK_INVALID',
          cause: error,
        );
      }
      return AppFailure(
        message.isEmpty
            ? 'Authentication failed. Please request a new reset link and try again.'
            : message,
        code: 'AUTH',
        cause: error,
      );
    }
    const map = <String, String>{
      'AUTH_REQUIRED': 'Please sign in to continue.',
      'INVALID_PHONE': 'Enter a valid phone number, e.g. +263771234567.',
      'PHONE_VERIFICATION_FAILED':
          'The phone number could not be verified. Please try again.',
      'DRIVER_RESPONSE_PENDING':
          'Your selected driver has not responded yet. Please wait for the response or expiry.',
      'DRIVER_NOT_AVAILABLE':
          'That driver is no longer available. Please choose another driver.',
      'DRIVER_LOCATION_STALE_OR_TOO_FAR':
          'That driver is no longer nearby. Please choose another available driver.',
      'DRIVER_VEHICLE_CAPACITY_UNAVAILABLE':
          'That vehicle cannot accommodate your passenger count.',
      'DRIVER_ALREADY_RESERVED_OR_BOOKING_ASSIGNED':
          'That driver or ride has just been reserved. Refresh and choose again.',
      'DRIVER_OFFER_EXPIRED':
          'This ride request expired before you could respond.',
      'DRIVER_NOT_ONLINE_OR_LOCATION_STALE':
          'Go online and enable precise GPS before accepting a ride.',
      'INVALID_LUGGAGE_DETAILS':
          'Enter a valid number of luggage pieces and total weight in kilograms.',
      'QUOTE_EXPIRED': 'This fare quote expired. Please request a new fare.',
      'QUOTE_NOT_FOUND':
          'This fare quote is no longer available. Request a fresh fare and try again.',
      'UNSUPPORTED_CURRENCY': 'Choose USD or ZAR for this booking.',
      'RATE_LIMITED':
          'Too many requests. Please wait a few minutes before requesting another fare or ride.',
      'NOT_AUTHORISED':
          'You are not authorised to perform this action. Please sign in again.',
      'QUOTE_ALREADY_USED': 'That fare was already used for a booking.',
      'QUOTE_NOT_OWNED': 'This fare quote belongs to another account.',
      'SERVICE_UNAVAILABLE': 'This service is not available right now.',
      'SERVICE_AREA_INACTIVE': 'SLIDE is not operating in this area yet.',
      'PICKUP_OUTSIDE_SERVICE_COVERAGE':
          'Your pickup is outside SLIDE’s active service coverage. Move the pickup pin into an active service zone.',
      'DROPOFF_OUTSIDE_SERVICE_COVERAGE':
          'Your destination is outside SLIDE’s active service coverage. Choose a destination inside an active service zone.',
      'NO_ACTIVE_SERVICE_ZONES':
          'Bookings are temporarily unavailable in this area. Please try again later.',
      'QUOTE_PASSENGER_COUNT_MISMATCH':
          'The passenger count changed after the fare was calculated. Refresh the fare and try again.',
      'EXCHANGE_RATE_UNAVAILABLE':
          'The USD/ZAR exchange rate is temporarily unavailable. Please try again later.',
      'CURRENCY_CONVERSION_UNSUPPORTED':
          'That currency conversion is not available for this trip.',
      'ACCOUNT_SUSPENDED':
          'This account cannot request rides. Contact SLIDE support for assistance.',
      'PROFILE_NOT_FOUND':
          'Your rider profile is incomplete. Sign out and back in, or contact SLIDE support.',
      'RATE_LIMIT_EXCEEDED':
          'Too many requests. Please wait a few minutes and try again.',
      'NO_ACTIVE_PRICING_RULE': 'Pricing is not configured for this service.',
      'DISTANCE_EXCEEDS_LIMIT': 'That trip is longer than this service allows.',
      'BOOKING_ALREADY_ASSIGNED': 'Another driver just accepted this ride.',
      'NO_OFFER_FOR_DRIVER': 'This request is no longer offered to you.',
      'NOT_ASSIGNED_DRIVER': 'You are not assigned to this trip.',
      'DRIVER_NOT_APPROVED': 'Your driver account is not approved yet.',
      'DRIVER_PROFILE_REQUIRED': 'Complete driver onboarding first.',
      'DRIVER_BUSY': 'That driver is already on another trip.',
      'INVALID_BOOKING_STATE': 'This trip has already moved on.',
      'CANNOT_CANCEL_IN_PROGRESS':
          'A trip in progress cannot be cancelled here.',
      'CASH_AMOUNT_MISMATCH': 'The amount does not match the confirmed fare.',
      'PAYMENT_ALREADY_SETTLED': 'This trip has already been paid.',
      'PAYMENT_AMOUNT_MISMATCH': 'The provider amount does not match the fare.',
      'SERVICE_ROLE_REQUIRED': 'This action is restricted to the server.',
      'ADMIN_REQUIRED': 'Administrator access is required.',
      'SUPER_ADMIN_REQUIRED': 'Super administrator access is required.',
      'DOCUMENTS_NOT_VERIFIED':
          'Identity, licence and vehicle documents must be approved first.',
      'VEHICLE_NOT_VERIFIED': 'A verified vehicle is required first.',
      'SHARED_CAPACITY_EXCEEDED': 'This shared ride is full.',
      'INVALID_PASSENGER_COUNT':
          'That many passengers is not allowed for this service.',
      'RATING_REQUIRES_COMPLETED_TRIP':
          'You can rate after the trip is complete.',
      'INVALID_RATING': 'Choose a rating from 1 to 5 stars.',
      'INVALID_BOOKING_REFERENCE': 'That booking reference was not found.',
    };

    for (final entry in map.entries) {
      if (raw.contains(entry.key)) {
        return AppFailure(entry.value, code: entry.key, cause: error);
      }
    }

    if (raw.contains('SocketException') ||
        raw.contains('ClientException') ||
        raw.contains('Failed host lookup') ||
        raw.contains('Connection refused')) {
      return const AppFailure(
        'No connection. Check your network and try again.',
        code: 'NETWORK',
      );
    }
    if (raw.contains('Invalid login credentials')) {
      return const AppFailure('Email or password is incorrect.', code: 'AUTH');
    }
    if (raw.contains('Email not confirmed')) {
      return const AppFailure(
        'Confirm your email address before signing in.',
        code: 'AUTH',
      );
    }
    if (raw.contains('User already registered')) {
      return const AppFailure(
        'An account with this email already exists.',
        code: 'AUTH',
      );
    }
    if (raw.contains('JWT expired') || raw.contains('invalid JWT')) {
      return const AppFailure(
        'Your session expired. Please sign in again.',
        code: 'AUTH',
      );
    }
    return AppFailure(
      'Something went wrong. Please try again.',
      code: 'UNKNOWN',
      cause: error,
    );
  }
}
