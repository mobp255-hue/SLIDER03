import 'package:flutter_test/flutter_test.dart';
import 'package:slide/core/utils/failures.dart';

void main() {
  group('AppFailure.from', () {
    test('explains when pickup is outside the active service area', () {
      final failure = AppFailure.from(
        Exception('PICKUP_OUTSIDE_SERVICE_COVERAGE'),
      );

      expect(failure.code, 'PICKUP_OUTSIDE_SERVICE_COVERAGE');
      expect(failure.message, contains('active service coverage'));
    });

    test('explains when drop-off is outside the active service area', () {
      final failure = AppFailure.from(
        Exception('DROPOFF_OUTSIDE_SERVICE_COVERAGE'),
      );

      expect(failure.code, 'DROPOFF_OUTSIDE_SERVICE_COVERAGE');
      expect(failure.message, contains('destination'));
    });

    test('explains fare quote expiry and rate limiting', () {
      final expired = AppFailure.from(Exception('QUOTE_EXPIRED'));
      final limited = AppFailure.from(Exception('RATE_LIMITED'));

      expect(expired.message, contains('request a new fare'));
      expect(limited.message, contains('wait a few minutes'));
    });

    test('preserves a previously mapped actionable failure', () {
      const failure = AppFailure('Allow precise GPS.', code: 'GPS_REQUIRED');
      expect(AppFailure.from(failure), same(failure));
    });

    test('keeps unknown failures distinguishable', () {
      final failure = AppFailure.from(Exception('unmapped backend error'));

      expect(failure.code, 'UNKNOWN');
      expect(failure.message, contains('Something went wrong'));
    });
  });
}
