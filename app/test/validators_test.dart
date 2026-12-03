import 'package:flutter_test/flutter_test.dart';
import 'package:slide/core/utils/validators.dart';

void main() {
  test('email validation', () {
    expect(Validators.email('rider@example.com'), isNull);
    expect(Validators.email('not-an-email'), isNotNull);
    expect(Validators.email(''), isNotNull);
  });

  test('password requires at least eight characters', () {
    expect(Validators.password('short1'), isNotNull);
    expect(Validators.password('longenough1'), isNull);
  });

  test('phone accepts Zimbabwean formats', () {
    expect(Validators.phone('+263 77 123 4567'), isNull);
    expect(Validators.phone('0771234567'), isNull);
    expect(Validators.phone('12'), isNotNull);
  });

  test('vehicle registration rejects junk', () {
    expect(Validators.vehicleRegistration('ABC 1234'), isNull);
    expect(Validators.vehicleRegistration('A'), isNotNull);
  });
}
