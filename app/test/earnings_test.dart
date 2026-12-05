import 'package:flutter_test/flutter_test.dart';
import 'package:slide/core/models/driver.dart';

DriverEarning earning({
  required num gross,
  num commission = 0,
  String currency = 'ZAR',
  DateTime? at,
}) {
  return DriverEarning(
    id: 'e',
    bookingId: 'b',
    currencyCode: currency,
    grossAmount: gross,
    commissionRate: 0,
    commissionAmount: commission,
    netAmount: gross - commission,
    earnedAt: at ?? DateTime.now(),
    payoutStatus: 'pending',
  );
}

void main() {
  group('EarningsSummary', () {
    test('aggregates today, week, month and total', () {
      final now = DateTime.now();
      final summary = EarningsSummary.fromRows(
        [
          earning(gross: 40, at: now),
          earning(gross: 25, at: now.subtract(const Duration(days: 2))),
          earning(gross: 120, at: now.subtract(const Duration(days: 40))),
        ],
        currencyCode: 'ZAR',
      );
      expect(summary.today, 40);
      expect(summary.tripCount, 3);
      expect(summary.total, 185);
      expect(summary.month, lessThanOrEqualTo(summary.total));
    });

    test('never mixes currencies', () {
      final summary = EarningsSummary.fromRows(
        [
          earning(gross: 40, currency: 'ZAR'),
          earning(gross: 100, currency: 'USD'),
        ],
        currencyCode: 'ZAR',
      );
      expect(summary.total, 40);
      expect(summary.tripCount, 1);
      expect(summary.currencyCode, 'ZAR');
    });

    test('net earnings subtract commission', () {
      final summary = EarningsSummary.fromRows(
        [earning(gross: 40, commission: 2)],
        currencyCode: 'ZAR',
      );
      expect(summary.total, 38);
    });

    test('empty ledger is zero in the operating currency', () {
      final summary = EarningsSummary.fromRows(const [], currencyCode: 'ZAR');
      expect(summary.total, 0);
      expect(summary.tripCount, 0);
    });
  });
}
