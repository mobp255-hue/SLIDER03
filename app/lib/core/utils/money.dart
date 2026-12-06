import 'package:intl/intl.dart';

/// Currency-safe display helper.
///
/// Amounts are held as [num] (PostgreSQL NUMERIC arrives as a string, which is
/// parsed with [parse]) and are never converted between currencies implicitly.
abstract final class Money {
  static const Map<String, String> symbols = {
    'ZAR': 'R',
    'USD': r'$',
    'ZWG': 'ZiG ',
    'BWP': 'P',
    'GBP': '£',
    'EUR': '€',
  };

  static num parse(Object? value) {
    if (value == null) return 0;
    if (value is num) return value;
    return num.tryParse(value.toString()) ?? 0;
  }

  /// Two-decimal string without grouping, e.g. `40.00`.
  static String plain(num amount) =>
      NumberFormat('#0.00', 'en_US').format(amount);

  /// Display string, e.g. `R40.00`.
  static String format(num amount, String currency) {
    final symbol =
        symbols[currency.toUpperCase()] ?? '${currency.toUpperCase()} ';
    return '$symbol${plain(amount)}';
  }

  /// Compact display used on dense cards, e.g. `R1 240`.
  static String compact(num amount, String currency) {
    final symbol =
        symbols[currency.toUpperCase()] ?? '${currency.toUpperCase()} ';
    return '$symbol${NumberFormat('#,##0', 'en_US').format(amount)}';
  }

  /// Exact equality with a cent tolerance, for assertions and comparisons.
  static bool equals(num a, num b) => (a - b).abs() < 0.005;

  /// Commission amount for a gross fare, rounded half-up to cents.
  static num commission(num gross, num ratePercent) {
    if (ratePercent <= 0) return 0;
    final raw = gross * ratePercent / 100.0;
    return (raw * 100).round() / 100;
  }
}
