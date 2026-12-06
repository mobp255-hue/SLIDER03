import 'package:flutter_test/flutter_test.dart';
import 'package:slide/core/models/enums.dart';

void main() {
  group('BookingStatus', () {
    test('active statuses include the whole trip lifecycle', () {
      for (final status in [
        BookingStatus.requested,
        BookingStatus.searching,
        BookingStatus.assigned,
        BookingStatus.driverArriving,
        BookingStatus.driverArrived,
        BookingStatus.inProgress,
      ]) {
        expect(status.isActive, isTrue, reason: status.wire);
      }
    });

    test('terminal statuses are closed', () {
      for (final status in [
        BookingStatus.completed,
        BookingStatus.cancelled,
        BookingStatus.noDrivers,
        BookingStatus.expired,
      ]) {
        expect(status.isActive, isFalse, reason: status.wire);
        expect(status.isTerminal, isTrue, reason: status.wire);
      }
    });

    test('riders cannot cancel once the trip has started', () {
      expect(BookingStatus.assigned.canRiderCancel, isTrue);
      expect(BookingStatus.driverArrived.canRiderCancel, isTrue);
      expect(BookingStatus.inProgress.canRiderCancel, isFalse);
      expect(BookingStatus.completed.canRiderCancel, isFalse);
    });

    test('wire round trip is stable', () {
      for (final status in BookingStatus.values) {
        expect(BookingStatus.fromWire(status.wire), status);
      }
    });
  });

  group('PaymentMethod', () {
    test('cash is the only method that is always available', () {
      expect(PaymentMethod.cash.isDigital, isFalse);
      expect(PaymentMethod.ecocash.isDigital, isTrue);
      expect(PaymentMethod.innbucks.isDigital, isTrue);
      expect(PaymentMethod.card.isDigital, isTrue);
    });
  });

  group('DocumentType', () {
    test('approval requires three specific documents', () {
      expect(DocumentType.required, contains(DocumentType.nationalId));
      expect(DocumentType.required, contains(DocumentType.driversLicence));
      expect(DocumentType.required, contains(DocumentType.vehicleRegistration));
      expect(DocumentType.required.length, 3);
    });
  });
}
