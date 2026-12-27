import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/models/misc.dart';
import '../../../core/utils/failures.dart';

class RiderRepository {
  RiderRepository(this._client, {required String? userId}) : _userId = userId;

  final SupabaseClient _client;
  final String? _userId;

  bool get isCurrentSession =>
      _userId != null && _client.auth.currentUser?.id == _userId;

  String get _uid {
    if (!isCurrentSession) {
      throw const AppFailure('Please sign in.', code: 'AUTH_REQUIRED');
    }
    return _userId!;
  }

  Future<List<ServiceArea>> fetchActiveAreas() async {
    try {
      final rows = await _client
          .from('service_areas')
          .select()
          .eq('is_active', true)
          .order('created_at');
      return rows.map(ServiceArea.fromJson).toList();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<ServiceCoverage> fetchCoverage() async {
    try {
      final areas = await fetchActiveAreas();
      final zones = await _client
          .from('service_zones')
          .select('service_area_id, centre_lat, centre_lng, radius_km')
          .eq('is_active', true)
          .order('created_at');
      return ServiceCoverage(areas, zones.map(ServiceZone.fromJson).toList());
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<SlideService>> fetchServices(String areaId) async {
    try {
      final rows = await _client
          .from('services')
          .select()
          .eq('service_area_id', areaId)
          .eq('is_active', true)
          .order('sort_order');
      return rows.map(SlideService.fromJson).toList();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<PricingRule>> fetchPricing(String areaId) async {
    try {
      final rows = await _client
          .from('pricing_rules')
          .select('*, services!inner(service_area_id)')
          .eq('services.service_area_id', areaId)
          .isFilter('effective_to', null)
          .order('effective_from', ascending: false);
      return rows.map(PricingRule.fromJson).toList();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<FareQuote> quote({
    required String serviceId,
    required LatLng pickup,
    required LatLng dropoff,
    String? pickupAddress,
    String? dropoffAddress,
    required int passengerCount,
    required String currencyCode,
  }) async {
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'quote_fare_v2',
        params: {
          'p_service_id': serviceId,
          'p_pickup_lat': pickup.latitude,
          'p_pickup_lng': pickup.longitude,
          'p_dropoff_lat': dropoff.latitude,
          'p_dropoff_lng': dropoff.longitude,
          'p_pickup_address': pickupAddress,
          'p_dropoff_address': dropoffAddress,
          'p_passenger_count': passengerCount,
          'p_currency_code': currencyCode,
        },
      );
      return FareQuote.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<Booking> createBooking({
    required String quoteId,
    required PaymentMethod paymentMethod,
    int passengerCount = 1,
    bool driverChoice = false,
    bool luggageRequired = false,
    int luggagePieces = 0,
    num? luggageWeightKg,
  }) async {
    try {
      final row = await _client.rpc<Map<String, dynamic>>(
        'create_booking',
        params: {
          'p_quote_id': quoteId,
          'p_payment_method': paymentMethod.wire,
          'p_passenger_count': passengerCount,
          'p_driver_choice': driverChoice,
          'p_luggage_required': luggageRequired,
          'p_luggage_pieces': luggagePieces,
          'p_luggage_weight_kg': luggageWeightKg,
        },
      );
      return Booking.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  /// Returns the trip the rider should see right now: an active booking, or a
  /// just-finished one so the completion, receipt and rating screens are not
  /// lost when the app restarts.
  Future<BookingDetail?> fetchCurrentBooking() async {
    try {
      final active = await _client
          .from('v_booking_detail')
          .select()
          .eq('rider_id', _uid)
          .inFilter('status', [
            for (final s in BookingStatus.values)
              if (s.isActive) s.wire,
          ])
          .order('requested_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (active != null) return BookingDetail.fromJson(active);

      final latest = await _client
          .from('v_booking_detail')
          .select()
          .eq('rider_id', _uid)
          .order('requested_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (latest == null) return null;

      final detail = BookingDetail.fromJson(latest);
      final now = DateTime.now();
      final booking = detail.booking;
      if (booking.status == BookingStatus.completed &&
          booking.completedAt != null &&
          now.difference(booking.completedAt!).inMinutes < 30) {
        return detail;
      }
      if (booking.status == BookingStatus.cancelled &&
          booking.cancelledAt != null &&
          now.difference(booking.cancelledAt!).inMinutes < 5) {
        return detail;
      }
      return null;
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<BookingDetail?> fetchBooking(String id) async {
    final row = await _client
        .from('v_booking_detail')
        .select()
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : BookingDetail.fromJson(row);
  }

  Future<List<BookingDetail>> fetchHistory({int limit = 60}) async {
    try {
      final rows = await _client
          .from('v_booking_detail')
          .select()
          .eq('rider_id', _uid)
          .order('requested_at', ascending: false)
          .limit(limit);
      return rows.map(BookingDetail.fromJson).toList();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<AvailableDriver>> fetchAvailableDrivers(String bookingId) async {
    try {
      final rows = await _client.rpc<List<dynamic>>(
        'available_drivers_for_booking',
        params: {'p_booking_id': bookingId},
      );
      return rows
          .map(
            (row) =>
                AvailableDriver.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<PendingDriverOffer?> fetchPendingDriverOffer(String bookingId) async {
    try {
      final row = await _client.rpc<Map<String, dynamic>?>(
        'pending_driver_offer_for_booking',
        params: {'p_booking_id': bookingId},
      );
      return row == null ? null : PendingDriverOffer.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> selectDriverForBooking({
    required String bookingId,
    required String driverId,
  }) async {
    try {
      await _client.rpc<void>(
        'select_driver_for_booking',
        params: {'p_booking_id': bookingId, 'p_driver_id': driverId},
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<BookingEvent>> fetchEvents(String bookingId) async {
    final rows = await _client
        .from('booking_events')
        .select()
        .eq('booking_id', bookingId)
        .order('id');
    return rows.map(BookingEvent.fromJson).toList();
  }

  Future<Payment?> fetchPayment(String bookingId) async {
    final row = await _client
        .from('payments')
        .select()
        .eq('booking_id', bookingId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : Payment.fromJson(row);
  }

  Future<void> cancelBooking(String bookingId, {String? reason}) async {
    try {
      await _client.rpc<void>(
        'cancel_booking',
        params: {
          'p_booking_id': bookingId,
          'p_reason': reason ?? 'Cancelled by rider',
        },
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> submitRating({
    required String bookingId,
    required int stars,
    String? comment,
  }) async {
    try {
      await _client.rpc<void>(
        'submit_rating',
        params: {
          'p_booking_id': bookingId,
          'p_stars': stars,
          'p_comment': comment,
        },
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<PlatformSettings> fetchSettings() async {
    try {
      final rows = await _client.from('platform_settings').select();
      return PlatformSettings.fromRows(rows.cast<Map<String, dynamic>>());
    } catch (_) {
      return PlatformSettings.defaults;
    }
  }

  /// Realtime stream of the rider's bookings. Used together with a slow safety
  /// poll so a dropped socket cannot leave the trip screen stale.
  Stream<void> bookingChanges() {
    return _client
        .from('bookings')
        .stream(primaryKey: ['id'])
        .eq('rider_id', _uid)
        .map((_) {});
  }

  Stream<LatLng?> driverLocation(String driverId) {
    return _client
        .from('driver_locations')
        .stream(primaryKey: ['id'])
        .eq('driver_id', driverId)
        .order('recorded_at')
        .map((rows) {
          if (rows.isEmpty) return null;
          final row = rows.last;
          final lat = (row['lat'] as num?)?.toDouble();
          final lng = (row['lng'] as num?)?.toDouble();
          if (lat == null || lng == null) return null;
          return LatLng(lat, lng);
        });
  }

  Future<List<Map<String, dynamic>>> fetchDriverLocation(
    String driverId,
  ) async {
    final rows = await _client
        .from('driver_locations')
        .select('lat, lng, heading, recorded_at')
        .eq('driver_id', driverId)
        .order('recorded_at', ascending: false)
        .limit(1);
    return rows.cast<Map<String, dynamic>>();
  }
}
