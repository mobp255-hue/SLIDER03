import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/utils/failures.dart';

class DriverOffer {
  const DriverOffer({required this.detail, this.expiresAt, this.distanceKm});

  final BookingDetail detail;
  final DateTime? expiresAt;
  final num? distanceKm;

  Duration get remaining {
    if (expiresAt == null) return const Duration(seconds: 30);
    final d = expiresAt!.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }
}

class SharedPassenger {
  const SharedPassenger({
    required this.bookingId,
    required this.seat,
    required this.status,
    this.riderName,
    this.dropoff,
  });

  final String bookingId;
  final int seat;
  final String status;
  final String? riderName;
  final String? dropoff;
}

class DriverRepository {
  DriverRepository(this._client, {required String? userId}) : _userId = userId;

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

  Future<DriverProfile?> fetchMyProfile() async {
    try {
      final row = await _client
          .from('driver_profiles')
          .select()
          .eq('user_id', _uid)
          .maybeSingle();
      return row == null ? null : DriverProfile.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<DriverProfile> createProfile({
    required String fullName,
    required String phone,
    required String serviceAreaId,
    String? licenceNumber,
  }) async {
    try {
      final row = await _client
          .from('driver_profiles')
          .insert({
            'user_id': _uid,
            'service_area_id': serviceAreaId,
            'full_name': fullName.trim(),
            'phone': phone.trim(),
            'licence_number': licenceNumber?.trim(),
          })
          .select()
          .single();
      return DriverProfile.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> updateProfile({
    required String fullName,
    required String phone,
    String? licenceNumber,
  }) async {
    final profile = await fetchMyProfile();
    if (profile == null) throw const AppFailure('Driver profile not found.');
    try {
      await _client.from('driver_profiles').update({
        'full_name': fullName.trim(),
        'phone': phone.trim(),
        'licence_number': licenceNumber?.trim(),
      }).eq('id', profile.id);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<Vehicle>> fetchVehicles(String driverId) async {
    final rows = await _client
        .from('vehicles')
        .select()
        .eq('driver_id', driverId)
        .order('created_at', ascending: false);
    return rows.map(Vehicle.fromJson).toList();
  }

  Future<Vehicle> saveVehicle({
    required String driverId,
    String? id,
    required String make,
    required String model,
    required String colour,
    required String registration,
    required int seats,
    int? year,
  }) async {
    try {
      final payload = {
        'driver_id': driverId,
        'make': make.trim(),
        'model': model.trim(),
        'colour': colour.trim(),
        'registration': registration.trim().toUpperCase(),
        'seats': seats,
        'year': year,
        'is_active': true,
      };
      final row = id == null
          ? await _client.from('vehicles').insert(payload).select().single()
          : await _client
              .from('vehicles')
              .update(payload)
              .eq('id', id)
              .select()
              .single();
      return Vehicle.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<DriverDocument>> fetchDocuments(String driverId) async {
    final rows = await _client
        .from('driver_documents')
        .select()
        .eq('driver_id', driverId);
    return rows.map(DriverDocument.fromJson).toList();
  }

  Future<DriverDocument> replaceDocument({
    required String driverId,
    required DocumentType type,
    required String storagePath,
  }) async {
    try {
      // Unique (driver_id, doc_type): replace the previous upload. Approved
      // documents are immutable, so the delete policy rejects that case.
      await _client
          .from('driver_documents')
          .delete()
          .eq('driver_id', driverId)
          .eq('doc_type', type.wire)
          .neq('status', 'approved');
      final row = await _client
          .from('driver_documents')
          .insert({
            'driver_id': driverId,
            'doc_type': type.wire,
            'storage_path': storagePath,
          })
          .select()
          .single();
      return DriverDocument.fromJson(row);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> setOnline(bool online) async {
    try {
      if (!isCurrentSession) {
        throw const AppFailure('Please sign in.', code: 'AUTH_REQUIRED');
      }
      await _client.rpc<void>(
        'set_driver_online',
        params: {'p_online': online},
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> updateLocation(
    LatLng point, {
    double? heading,
    double? speed,
  }) async {
    try {
      if (!isCurrentSession) {
        throw const AppFailure('Please sign in.', code: 'AUTH_REQUIRED');
      }
      await _client.rpc<void>(
        'update_driver_location',
        params: {
          'p_lat': point.latitude,
          'p_lng': point.longitude,
          'p_heading': heading,
          'p_speed_kph': speed,
        },
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<DriverOffer>> fetchOffers(String driverId) async {
    try {
      final assignments = await _client
          .from('driver_assignments')
          .select('booking_id, expires_at, distance_to_pickup_km')
          .eq('driver_id', driverId)
          .eq('status', 'offered')
          .gt('expires_at', DateTime.now().toUtc().toIso8601String())
          .order('offered_at', ascending: false);
      if (assignments.isEmpty) return const [];

      final ids = assignments.map((a) => a['booking_id'] as String).toList();
      final rows =
          await _client.from('v_booking_detail').select().inFilter('id', ids);
      final byId = {
        for (final row in rows)
          row['id'] as String: BookingDetail.fromJson(row),
      };

      return [
        for (final assignment in assignments)
          if (byId[assignment['booking_id'] as String] != null)
            DriverOffer(
              detail: byId[assignment['booking_id'] as String]!,
              expiresAt: DateTime.tryParse(
                (assignment['expires_at'] as String?) ?? '',
              ),
              distanceKm: assignment['distance_to_pickup_km'] as num?,
            ),
      ];
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<BookingDetail>> fetchActiveTrips(String driverId) async {
    final rows = await _client
        .from('v_booking_detail')
        .select()
        .eq('driver_id', driverId)
        .inFilter('status', [
      for (final s in BookingStatus.values)
        if (s.isActive) s.wire,
    ]).order('requested_at', ascending: false);
    return rows.map(BookingDetail.fromJson).toList();
  }

  Future<BookingDetail?> fetchTrip(String bookingId) async {
    final row = await _client
        .from('v_booking_detail')
        .select()
        .eq('id', bookingId)
        .maybeSingle();
    return row == null ? null : BookingDetail.fromJson(row);
  }

  Future<void> accept(String bookingId) async {
    try {
      await _client.rpc<void>(
        'accept_booking',
        params: {'p_booking_id': bookingId},
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> reject(String bookingId, {String? reason}) async {
    try {
      await _client.rpc<void>(
        'reject_booking',
        params: {
          'p_booking_id': bookingId,
          'p_reason': reason ?? 'Driver declined',
        },
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> markArrived(String bookingId) async {
    try {
      await _client.rpc<void>(
        'driver_arrived',
        params: {'p_booking_id': bookingId},
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> startTrip(String bookingId, LatLng point) async {
    try {
      await _client.rpc<void>(
        'start_trip',
        params: {
          'p_booking_id': bookingId,
          'p_lat': point.latitude,
          'p_lng': point.longitude,
        },
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> completeTrip(
    String bookingId, {
    num? cashAmount,
    LatLng? point,
  }) async {
    try {
      await _client.rpc<void>(
        'complete_trip',
        params: {
          'p_booking_id': bookingId,
          'p_cash_amount': cashAmount,
          'p_lat': point?.latitude,
          'p_lng': point?.longitude,
        },
      );
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<DriverEarning>> fetchEarnings(
    String driverId, {
    int limit = 200,
  }) async {
    final rows = await _client
        .from('driver_earnings')
        .select()
        .eq('driver_id', driverId)
        .order('earned_at', ascending: false)
        .limit(limit);
    return rows.map(DriverEarning.fromJson).toList();
  }

  Future<List<BookingDetail>> fetchTripHistory(
    String driverId, {
    int limit = 60,
  }) async {
    final rows = await _client
        .from('v_booking_detail')
        .select()
        .eq('driver_id', driverId)
        .inFilter('status', ['completed', 'cancelled', 'no_drivers', 'expired'])
        .order('requested_at', ascending: false)
        .limit(limit);
    return rows.map(BookingDetail.fromJson).toList();
  }

  Future<List<SharedPassenger>> fetchSharedPassengers(String bookingId) async {
    final link = await _client
        .from('shared_trip_passengers')
        .select('trip_id')
        .eq('booking_id', bookingId)
        .maybeSingle();
    if (link == null) return const [];
    final rows = await _client
        .from('shared_trip_passengers')
        .select(
          'booking_id, seat_number, status, bookings(rider_id, dropoff_address, profiles(full_name))',
        )
        .eq('trip_id', link['trip_id'] as String)
        .order('seat_number');
    return rows.map((row) {
      final booking = row['bookings'] as Map<String, dynamic>?;
      final profile = booking?['profiles'] as Map<String, dynamic>?;
      return SharedPassenger(
        bookingId: row['booking_id'] as String,
        seat: (row['seat_number'] as num).toInt(),
        status: (row['status'] as String?) ?? 'pending',
        riderName: profile?['full_name'] as String?,
        dropoff: booking?['dropoff_address'] as String?,
      );
    }).toList();
  }

  Stream<void> assignmentChanges(String driverId) {
    return _client
        .from('driver_assignments')
        .stream(primaryKey: ['id'])
        .eq('driver_id', driverId)
        .map((_) {});
  }

  Stream<void> tripChanges(String driverId) {
    return _client.from('bookings').stream(primaryKey: ['id']).map((_) {});
  }
}
