import 'package:flutter_test/flutter_test.dart';
import 'package:slide/core/utils/money.dart';

void main() {
  group('Money.format', () {
    test('formats ZAR with the R symbol and two decimals', () {
      expect(Money.format(25, 'ZAR'), 'R25.00');
      expect(Money.format(15.5, 'ZAR'), 'R15.50');
    });

    test('formats other supported currencies', () {
      expect(Money.format(10, 'USD'), r'$10.00');
      expect(Money.format(10, 'ZWG'), 'ZiG 10.00');
    });

    test('never converts or rounds across currencies', () {
      expect(Money.format(0, 'ZAR'), 'R0.00');
      expect(Money.format(120.006, 'ZAR'), 'R120.01');
    });
  });

  group('Money.parse', () {
    test('parses numbers and strings', () {
      expect(Money.parse('25.50'), 25.5);
      expect(Money.parse(40), 40);
      expect(Money.parse('  '), 0);
      expect(Money.parse(null), 0);
    });
  });

  group('Money.commission', () {
    test('zero rate keeps the full fare', () {
      expect(Money.commission(40, 0), 0);
    });

    test('five percent is capped by policy input', () {
      expect(Money.commission(40, 5), 2);
      expect(Money.commission(25, 5), 1.25);
    });

    test('rounds to cents', () {
      expect(Money.commission(33.33, 5), 1.67);
    });
  });

  test('Money.equals tolerates float noise but not real differences', () {
    expect(Money.equals(25.0, 25.001), isTrue);
    expect(Money.equals(25.0, 25.5), isFalse);
  });
}
