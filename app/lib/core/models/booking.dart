import 'enums.dart';

class FareQuote {
  const FareQuote({
    required this.id,
    required this.serviceId,
    required this.serviceAreaId,
    required this.pricingRuleId,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropoffLat,
    required this.dropoffLng,
    required this.distanceKm,
    required this.durationMin,
    required this.baseFare,
    required this.distanceFare,
    required this.timeFare,
    required this.totalFare,
    required this.currencyCode,
    this.passengerCount = 1,
    required this.expiresAt,
    this.pickupAddress,
    this.dropoffAddress,
  });

  final String id;
  final String serviceId;
  final String serviceAreaId;
  final String pricingRuleId;
  final double pickupLat;
  final double pickupLng;
  final double dropoffLat;
  final double dropoffLng;
  final String? pickupAddress;
  final String? dropoffAddress;
  final num distanceKm;
  final num durationMin;
  final num baseFare;
  final num distanceFare;
  final num timeFare;
  final num totalFare;
  final String currencyCode;
  final int passengerCount;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  Duration get remaining {
    final d = expiresAt.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  factory FareQuote.fromJson(Map<String, dynamic> json) {
    final snapshot =
        (json['pricing_snapshot'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{};
    return FareQuote(
      id: json['id'] as String,
      serviceId: json['service_id'] as String,
      serviceAreaId: json['service_area_id'] as String,
      pricingRuleId: json['pricing_rule_id'] as String,
      pickupLat: (json['pickup_lat'] as num).toDouble(),
      pickupLng: (json['pickup_lng'] as num).toDouble(),
      dropoffLat: (json['dropoff_lat'] as num).toDouble(),
      dropoffLng: (json['dropoff_lng'] as num).toDouble(),
      pickupAddress: json['pickup_address'] as String?,
      dropoffAddress: json['dropoff_address'] as String?,
      distanceKm: (json['distance_km'] as num?) ?? 0,
      durationMin: (json['duration_min'] as num?) ?? 0,
      baseFare: (json['base_fare'] as num?) ?? 0,
      distanceFare: (json['distance_fare'] as num?) ?? 0,
      timeFare: (json['time_fare'] as num?) ?? 0,
      totalFare: (json['total_fare'] as num?) ?? 0,
      currencyCode: (json['currency_code'] as String?) ?? 'ZAR',
      passengerCount: (snapshot['passenger_count'] as num?)?.toInt() ?? 1,
      expiresAt: DateTime.parse(json['expires_at'] as String),
    );
  }
}

class Booking {
  const Booking({
    required this.id,
    required this.reference,
    required this.riderId,
    required this.serviceId,
    required this.serviceAreaId,
    required this.status,
    required this.paymentMethod,
    required this.currencyCode,
    required this.fareTotal,
    required this.distanceKm,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropoffLat,
    required this.dropoffLng,
    required this.passengerCount,
    required this.isShared,
    required this.requestedAt,
    this.pickupAddress,
    this.dropoffAddress,
    this.assignedAt,
    this.startedAt,
    this.completedAt,
    this.cancelledAt,
    this.cancellationReason,
    this.dispatchMode,
    this.luggageRequired = false,
    this.luggagePieces = 0,
    this.luggageWeightKg,
  });

  final String id;
  final String reference;
  final String riderId;
  final String serviceId;
  final String serviceAreaId;
  final BookingStatus status;
  final PaymentMethod paymentMethod;
  final String currencyCode;
  final num fareTotal;
  final num distanceKm;
  final double pickupLat;
  final double pickupLng;
  final double dropoffLat;
  final double dropoffLng;
  final String? pickupAddress;
  final String? dropoffAddress;
  final int passengerCount;
  final bool isShared;
  final DateTime requestedAt;
  final DateTime? assignedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;
  final String? cancellationReason;
  final String? dispatchMode;
  final bool luggageRequired;
  final int luggagePieces;
  final num? luggageWeightKg;

  bool get isActive => status.isActive;

  factory Booking.fromJson(Map<String, dynamic> json) => Booking(
        id: json['id'] as String,
        reference: json['reference'] as String,
        riderId: json['rider_id'] as String,
        serviceId: json['service_id'] as String,
        serviceAreaId: json['service_area_id'] as String,
        status: BookingStatus.fromWire(json['status'] as String?),
        paymentMethod:
            PaymentMethod.fromWire(json['payment_method'] as String?),
        currencyCode: (json['currency_code'] as String?) ?? 'ZAR',
        fareTotal: (json['fare_total'] as num?) ?? 0,
        distanceKm: (json['distance_km'] as num?) ?? 0,
        pickupLat: (json['pickup_lat'] as num).toDouble(),
        pickupLng: (json['pickup_lng'] as num).toDouble(),
        dropoffLat: (json['dropoff_lat'] as num).toDouble(),
        dropoffLng: (json['dropoff_lng'] as num).toDouble(),
        pickupAddress: json['pickup_address'] as String?,
        dropoffAddress: json['dropoff_address'] as String?,
        passengerCount: (json['passenger_count'] as num?)?.toInt() ?? 1,
        isShared: (json['is_shared'] as bool?) ?? false,
        requestedAt: DateTime.parse(json['requested_at'] as String),
        assignedAt: DateTime.tryParse((json['assigned_at'] as String?) ?? ''),
        startedAt: DateTime.tryParse((json['started_at'] as String?) ?? ''),
        completedAt: DateTime.tryParse((json['completed_at'] as String?) ?? ''),
        cancelledAt: DateTime.tryParse((json['cancelled_at'] as String?) ?? ''),
        cancellationReason: json['cancellation_reason'] as String?,
        dispatchMode: json['dispatch_mode'] as String?,
        luggageRequired: (json['luggage_required'] as bool?) ?? false,
        luggagePieces: (json['luggage_pieces'] as num?)?.toInt() ?? 0,
        luggageWeightKg: json['luggage_weight_kg'] as num?,
      );
}

/// Row of `v_booking_detail`: a booking joined to its rider, driver and vehicle.
class BookingDetail {
  const BookingDetail({
    required this.booking,
    this.riderName,
    this.riderPhone,
    this.driverId,
    this.driverName,
    this.driverPhone,
    this.driverRating,
    this.driverAvatarUrl,
    this.vehicleMake,
    this.vehicleModel,
    this.vehicleRegistration,
    this.vehicleColour,
  });

  final Booking booking;
  final String? riderName;
  final String? riderPhone;
  final String? driverId;
  final String? driverName;
  final String? driverPhone;
  final num? driverRating;
  final String? driverAvatarUrl;
  final String? vehicleMake;
  final String? vehicleModel;
  final String? vehicleRegistration;
  final String? vehicleColour;

  bool get isShared => booking.isShared;

  String get vehicleLabel {
    final parts = [vehicleMake, vehicleModel]
        .whereType<String>()
        .where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'Vehicle' : parts.join(' ');
  }

  factory BookingDetail.fromJson(Map<String, dynamic> json) => BookingDetail(
        booking: Booking.fromJson(json),
        riderName: json['rider_name'] as String?,
        riderPhone: json['rider_phone'] as String?,
        driverId: json['driver_id'] as String?,
        driverName: json['driver_name'] as String?,
        driverPhone: json['driver_phone'] as String?,
        driverRating: json['driver_rating'] as num?,
        driverAvatarUrl: json['driver_avatar_url'] as String?,
        vehicleMake: json['vehicle_make'] as String?,
        vehicleModel: json['vehicle_model'] as String?,
        vehicleRegistration: json['vehicle_registration'] as String?,
        vehicleColour: json['vehicle_colour'] as String?,
      );
}

class Trip {
  const Trip({
    required this.id,
    required this.bookingId,
    required this.driverId,
    required this.status,
    this.arrivedAt,
    this.startedAt,
    this.completedAt,
    this.distanceKm = 0,
    this.fareTotal = 0,
    this.currencyCode = 'ZAR',
  });

  final String id;
  final String bookingId;
  final String driverId;
  final String status;
  final DateTime? arrivedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final num distanceKm;
  final num fareTotal;
  final String currencyCode;

  factory Trip.fromJson(Map<String, dynamic> json) => Trip(
        id: json['id'] as String,
        bookingId: json['booking_id'] as String,
        driverId: json['driver_id'] as String,
        status: (json['status'] as String?) ?? 'pending',
        arrivedAt: DateTime.tryParse((json['arrived_at'] as String?) ?? ''),
        startedAt: DateTime.tryParse((json['started_at'] as String?) ?? ''),
        completedAt: DateTime.tryParse((json['completed_at'] as String?) ?? ''),
        distanceKm: (json['distance_km'] as num?) ?? 0,
        fareTotal: (json['fare_total'] as num?) ?? 0,
        currencyCode: (json['currency_code'] as String?) ?? 'ZAR',
      );
}

class BookingEvent {
  const BookingEvent({
    required this.id,
    required this.bookingId,
    required this.eventType,
    required this.createdAt,
    this.payload = const {},
  });

  final int id;
  final String bookingId;
  final String eventType;
  final DateTime createdAt;
  final Map<String, dynamic> payload;

  String get label =>
      const {
        'booking_created': 'Booking created',
        'driver_offers_sent': 'Searching for a driver',
        'driver_assigned': 'Driver assigned',
        'driver_assigned_manually': 'Driver assigned by SLIDE',
        'driver_rejected': 'Driver declined',
        'no_drivers_available': 'No drivers available',
        'driver_arrived': 'Driver arrived',
        'trip_started': 'Trip started',
        'trip_completed': 'Trip completed',
        'cash_payment_recorded': 'Cash payment recorded',
        'digital_payment_confirmed': 'Payment confirmed',
        'booking_cancelled': 'Booking cancelled',
      }[eventType] ??
      eventType.replaceAll('_', ' ');

  factory BookingEvent.fromJson(Map<String, dynamic> json) => BookingEvent(
        id: (json['id'] as num).toInt(),
        bookingId: json['booking_id'] as String,
        eventType: json['event_type'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        payload: (json['payload'] as Map<String, dynamic>?) ?? const {},
      );
}
