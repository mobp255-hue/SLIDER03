import 'package:material_ui/material_ui.dart';

enum BookingStatus {
  requested('requested', 'Requested'),
  searching('searching', 'Finding a driver'),
  assigned('assigned', 'Driver assigned'),
  driverArriving('driver_arriving', 'Driver on the way'),
  driverArrived('driver_arrived', 'Driver arrived'),
  inProgress('in_progress', 'Trip in progress'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled'),
  expired('expired', 'Expired'),
  noDrivers('no_drivers', 'No drivers available');

  const BookingStatus(this.wire, this.label);

  final String wire;
  final String label;

  static BookingStatus fromWire(String? value) => values.firstWhere(
        (s) => s.wire == value,
        orElse: () => BookingStatus.requested,
      );

  bool get isActive => const {
        BookingStatus.requested,
        BookingStatus.searching,
        BookingStatus.assigned,
        BookingStatus.driverArriving,
        BookingStatus.driverArrived,
        BookingStatus.inProgress,
      }.contains(this);

  bool get isTerminal =>
      this == BookingStatus.completed ||
      this == BookingStatus.cancelled ||
      this == BookingStatus.expired ||
      this == BookingStatus.noDrivers;

  bool get canRiderCancel => isActive && this != BookingStatus.inProgress;

  bool get isPrePickup =>
      this == BookingStatus.assigned ||
      this == BookingStatus.driverArriving ||
      this == BookingStatus.driverArrived;
}

enum PaymentMethod {
  cash('cash', 'Cash', Icons.payments_outlined),
  ecocash('ecocash', 'EcoCash', Icons.phone_iphone),
  innbucks('innbucks', 'InnBucks', Icons.account_balance_wallet_outlined),
  card('card', 'Card', Icons.credit_card);

  const PaymentMethod(this.wire, this.label, this.icon);

  final String wire;
  final String label;
  final IconData icon;

  static PaymentMethod fromWire(String? value) => values.firstWhere(
        (m) => m.wire == value,
        orElse: () => PaymentMethod.cash,
      );

  bool get isDigital => this != PaymentMethod.cash;
}

enum PaymentStatus {
  pending('pending', 'Pending'),
  authorised('authorised', 'Authorised'),
  paid('paid', 'Paid'),
  failed('failed', 'Failed'),
  refunded('refunded', 'Refunded'),
  cancelled('cancelled', 'Cancelled');

  const PaymentStatus(this.wire, this.label);
  final String wire;
  final String label;

  static PaymentStatus fromWire(String? value) => values.firstWhere(
        (s) => s.wire == value,
        orElse: () => PaymentStatus.pending,
      );
}

enum DriverStatus {
  pending('pending', 'Pending review'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected'),
  suspended('suspended', 'Suspended');

  const DriverStatus(this.wire, this.label);
  final String wire;
  final String label;

  static DriverStatus fromWire(String? value) => values.firstWhere(
        (s) => s.wire == value,
        orElse: () => DriverStatus.pending,
      );
}

enum DocumentType {
  nationalId('national_id', 'National ID'),
  driversLicence('drivers_licence', 'Drivers licence'),
  vehicleRegistration('vehicle_registration', 'Vehicle registration'),
  vehiclePhoto('vehicle_photo', 'Vehicle photo'),
  profilePhoto('profile_photo', 'Profile photo'),
  insurance('insurance', 'Insurance'),
  policeClearance('police_clearance', 'Police clearance');

  const DocumentType(this.wire, this.label);
  final String wire;
  final String label;

  static DocumentType fromWire(String? value) => values.firstWhere(
        (t) => t.wire == value,
        orElse: () => DocumentType.nationalId,
      );

  /// Documents that must be approved before a driver can be approved.
  static const required = [
    DocumentType.nationalId,
    DocumentType.driversLicence,
    DocumentType.vehicleRegistration,
  ];
}

enum DocumentStatus {
  pending('pending', 'Pending'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected');

  const DocumentStatus(this.wire, this.label);
  final String wire;
  final String label;

  static DocumentStatus fromWire(String? value) => values.firstWhere(
        (s) => s.wire == value,
        orElse: () => DocumentStatus.pending,
      );
}

enum AssignmentStatus {
  offered('offered', 'Offered'),
  accepted('accepted', 'Accepted'),
  rejected('rejected', 'Rejected'),
  timedOut('timed_out', 'Timed out'),
  cancelled('cancelled', 'Cancelled'),
  completed('completed', 'Completed');

  const AssignmentStatus(this.wire, this.label);
  final String wire;
  final String label;

  static AssignmentStatus fromWire(String? value) => values.firstWhere(
        (s) => s.wire == value,
        orElse: () => AssignmentStatus.offered,
      );
}

enum ServiceCategory {
  shared('shared', 'Shared'),
  solo('solo', 'Solo'),
  distance('distance', 'Distance');

  const ServiceCategory(this.wire, this.label);
  final String wire;
  final String label;

  static ServiceCategory fromWire(String? value) => values.firstWhere(
        (s) => s.wire == value,
        orElse: () => ServiceCategory.solo,
      );
}
