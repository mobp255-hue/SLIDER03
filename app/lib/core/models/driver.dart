import 'enums.dart';

class DriverProfile {
  const DriverProfile({
    required this.id,
    required this.userId,
    required this.serviceAreaId,
    required this.status,
    required this.fullName,
    required this.isOnline,
    required this.isAvailable,
    required this.ratingAvg,
    required this.ratingCount,
    required this.completedTrips,
    this.phone,
    this.licenceNumber,
    this.rejectedReason,
    this.suspendedReason,
    this.approvedAt,
    this.lastOnlineAt,
  });

  final String id;
  final String userId;
  final String serviceAreaId;
  final DriverStatus status;
  final String fullName;
  final String? phone;
  final String? licenceNumber;
  final bool isOnline;
  final bool isAvailable;
  final num ratingAvg;
  final int ratingCount;
  final int completedTrips;
  final String? rejectedReason;
  final String? suspendedReason;
  final DateTime? approvedAt;
  final DateTime? lastOnlineAt;

  bool get isApproved => status == DriverStatus.approved;

  String get displayName =>
      fullName.trim().isEmpty ? 'SLIDE driver' : fullName.trim();

  factory DriverProfile.fromJson(Map<String, dynamic> json) => DriverProfile(
        id: json['id'] as String,
        userId: json['user_id'] as String,
        serviceAreaId: json['service_area_id'] as String,
        status: DriverStatus.fromWire(json['status'] as String?),
        fullName: (json['full_name'] as String?) ?? '',
        phone: json['phone'] as String?,
        licenceNumber: json['licence_number'] as String?,
        isOnline: (json['is_online'] as bool?) ?? false,
        isAvailable: (json['is_available'] as bool?) ?? false,
        ratingAvg: (json['rating_avg'] as num?) ?? 5,
        ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
        completedTrips: (json['completed_trips'] as num?)?.toInt() ?? 0,
        rejectedReason: json['rejected_reason'] as String?,
        suspendedReason: json['suspended_reason'] as String?,
        approvedAt: DateTime.tryParse((json['approved_at'] as String?) ?? ''),
        lastOnlineAt:
            DateTime.tryParse((json['last_online_at'] as String?) ?? ''),
      );
}

class Vehicle {
  const Vehicle({
    required this.id,
    required this.driverId,
    required this.make,
    required this.model,
    required this.colour,
    required this.registration,
    required this.seats,
    required this.isActive,
    required this.isVerified,
    this.year,
  });

  final String id;
  final String driverId;
  final String make;
  final String model;
  final String colour;
  final String registration;
  final int seats;
  final bool isActive;
  final bool isVerified;
  final int? year;

  String get label => '$make $model'.trim();

  factory Vehicle.fromJson(Map<String, dynamic> json) => Vehicle(
        id: json['id'] as String,
        driverId: json['driver_id'] as String,
        make: (json['make'] as String?) ?? '',
        model: (json['model'] as String?) ?? '',
        colour: (json['colour'] as String?) ?? '',
        registration: (json['registration'] as String?) ?? '',
        seats: (json['seats'] as num?)?.toInt() ?? 4,
        isActive: (json['is_active'] as bool?) ?? true,
        isVerified: (json['is_verified'] as bool?) ?? false,
        year: (json['year'] as num?)?.toInt(),
      );
}

class DriverDocument {
  const DriverDocument({
    required this.id,
    required this.driverId,
    required this.docType,
    required this.storagePath,
    required this.status,
    this.rejectionReason,
    this.createdAt,
  });

  final String id;
  final String driverId;
  final DocumentType docType;
  final String storagePath;
  final DocumentStatus status;
  final String? rejectionReason;
  final DateTime? createdAt;

  factory DriverDocument.fromJson(Map<String, dynamic> json) => DriverDocument(
        id: json['id'] as String,
        driverId: json['driver_id'] as String,
        docType: DocumentType.fromWire(json['doc_type'] as String?),
        storagePath: (json['storage_path'] as String?) ?? '',
        status: DocumentStatus.fromWire(json['status'] as String?),
        rejectionReason: json['rejection_reason'] as String?,
        createdAt: DateTime.tryParse((json['created_at'] as String?) ?? ''),
      );
}

class DriverEarning {
  const DriverEarning({
    required this.id,
    required this.bookingId,
    required this.currencyCode,
    required this.grossAmount,
    required this.commissionRate,
    required this.commissionAmount,
    required this.netAmount,
    required this.earnedAt,
    required this.payoutStatus,
  });

  final String id;
  final String bookingId;
  final String currencyCode;
  final num grossAmount;
  final num commissionRate;
  final num commissionAmount;
  final num netAmount;
  final DateTime earnedAt;
  final String payoutStatus;

  factory DriverEarning.fromJson(Map<String, dynamic> json) => DriverEarning(
        id: json['id'] as String,
        bookingId: json['booking_id'] as String,
        currencyCode: (json['currency_code'] as String?) ?? 'ZAR',
        grossAmount: (json['gross_amount'] as num?) ?? 0,
        commissionRate: (json['commission_rate'] as num?) ?? 0,
        commissionAmount: (json['commission_amount'] as num?) ?? 0,
        netAmount: (json['net_amount'] as num?) ?? 0,
        earnedAt: DateTime.parse(json['earned_at'] as String),
        payoutStatus: (json['payout_status'] as String?) ?? 'pending',
      );
}

class EarningsSummary {
  const EarningsSummary({
    required this.today,
    required this.week,
    required this.month,
    required this.total,
    required this.tripCount,
    required this.currencyCode,
  });

  final num today;
  final num week;
  final num month;
  final num total;
  final int tripCount;
  final String currencyCode;

  static const empty = EarningsSummary(
    today: 0,
    week: 0,
    month: 0,
    total: 0,
    tripCount: 0,
    currencyCode: 'ZAR',
  );

  /// Aggregates earnings rows. Rows in different currencies are never mixed:
  /// only rows matching [currencyCode] are summed.
  factory EarningsSummary.fromRows(
    List<DriverEarning> rows, {
    required String currencyCode,
  }) {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final startOfWeek = startOfDay.subtract(
      Duration(days: startOfDay.weekday - 1),
    );
    final startOfMonth = DateTime(now.year, now.month, 1);

    num today = 0, week = 0, month = 0, total = 0;
    var count = 0;
    for (final row in rows) {
      if (row.currencyCode != currencyCode) continue;
      final at = row.earnedAt.toLocal();
      total += row.netAmount;
      count += 1;
      if (!at.isBefore(startOfMonth)) month += row.netAmount;
      if (!at.isBefore(startOfWeek)) week += row.netAmount;
      if (!at.isBefore(startOfDay)) today += row.netAmount;
    }
    return EarningsSummary(
      today: today,
      week: week,
      month: month,
      total: total,
      tripCount: count,
      currencyCode: currencyCode,
    );
  }
}

class Payment {
  const Payment({
    required this.id,
    required this.bookingId,
    required this.method,
    required this.status,
    required this.amount,
    required this.currencyCode,
    this.providerReference,
    this.paidAt,
    this.createdAt,
  });

  final String id;
  final String bookingId;
  final PaymentMethod method;
  final PaymentStatus status;
  final num amount;
  final String currencyCode;
  final String? providerReference;
  final DateTime? paidAt;
  final DateTime? createdAt;

  factory Payment.fromJson(Map<String, dynamic> json) => Payment(
        id: json['id'] as String,
        bookingId: json['booking_id'] as String,
        method: PaymentMethod.fromWire(json['method'] as String?),
        status: PaymentStatus.fromWire(json['status'] as String?),
        amount: (json['amount'] as num?) ?? 0,
        currencyCode: (json['currency_code'] as String?) ?? 'ZAR',
        providerReference: json['provider_reference'] as String?,
        paidAt: DateTime.tryParse((json['paid_at'] as String?) ?? ''),
        createdAt: DateTime.tryParse((json['created_at'] as String?) ?? ''),
      );
}

/// A privacy-limited driver option returned only for the signed-in rider's
/// own unassigned booking.
class AvailableDriver {
  const AvailableDriver({
    required this.id,
    required this.name,
    required this.rating,
    required this.ratingCount,
    required this.completedTrips,
    required this.vehicleMake,
    required this.vehicleModel,
    required this.vehicleColour,
    required this.vehicleRegistration,
    required this.vehicleSeats,
    required this.distanceKm,
    this.etaMinutes = 0,
    this.avatarUrl,
  });

  final String id;
  final String name;
  final num rating;
  final int ratingCount;
  final int completedTrips;
  final String vehicleMake;
  final String vehicleModel;
  final String vehicleColour;
  final String vehicleRegistration;
  final int vehicleSeats;
  final num distanceKm;
  final int etaMinutes;
  final String? avatarUrl;

  String get vehicleLabel => '$vehicleMake $vehicleModel'.trim();

  factory AvailableDriver.fromJson(Map<String, dynamic> json) =>
      AvailableDriver(
        id: json['driver_id'] as String,
        name: (json['driver_name'] as String?) ?? 'SLIDE driver',
        rating: (json['rating_avg'] as num?) ?? 0,
        ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
        completedTrips: (json['completed_trips'] as num?)?.toInt() ?? 0,
        vehicleMake: (json['vehicle_make'] as String?) ?? '',
        vehicleModel: (json['vehicle_model'] as String?) ?? '',
        vehicleColour: (json['vehicle_colour'] as String?) ?? '',
        vehicleRegistration: (json['vehicle_registration'] as String?) ?? '',
        vehicleSeats: (json['vehicle_seats'] as num?)?.toInt() ?? 0,
        distanceKm: (json['distance_km'] as num?) ?? 0,
        etaMinutes: (json['eta_minutes'] as num?)?.toInt() ?? 0,
        avatarUrl: json['avatar_url'] as String?,
      );
}

class PendingDriverOffer {
  const PendingDriverOffer({
    required this.driverName,
    required this.vehicleLabel,
    required this.expiresAt,
  });
  final String driverName;
  final String vehicleLabel;
  final DateTime? expiresAt;
  factory PendingDriverOffer.fromJson(Map<String, dynamic> json) =>
      PendingDriverOffer(
        driverName: (json['driver_name'] as String?) ?? 'SLIDE driver',
        vehicleLabel: (json['vehicle_label'] as String?) ?? 'Vehicle',
        expiresAt: DateTime.tryParse((json['expires_at'] as String?) ?? ''),
      );
}
