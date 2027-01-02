import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/models/misc.dart';
import '../../../core/utils/failures.dart';

class AdminRepository {
  AdminRepository(this._client);

  final SupabaseClient _client;

  Future<void> createMarket(
      {required String city,
      required String code,
      required String currency,
      required double lat,
      required double lng,
      required double radius}) async {
    try {
      await _client.rpc('admin_create_service_area', params: {
        'p_city': city,
        'p_code': code,
        'p_currency': currency,
        'p_lat': lat,
        'p_lng': lng,
        'p_radius': radius
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<Map<String, dynamic>> overview() async {
    try {
      return await _client.from('v_admin_overview').select().single();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<Map<String, dynamic>>> drivers({
    String? status,
    String? search,
  }) async {
    try {
      var query = _client.from('driver_profiles').select();
      if (status != null) query = query.eq('status', status);
      if (search != null && search.trim().isNotEmpty) {
        query = query.ilike('full_name', '%${search.trim()}%');
      }
      final rows = await query.order('created_at', ascending: false).limit(200);
      return rows.cast<Map<String, dynamic>>();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<Map<String, dynamic>>> riders({String? search}) async {
    try {
      var query = _client.from('profiles').select(
          'id, full_name, phone, email, is_suspended, created_at, user_roles(role)');
      if (search != null && search.trim().isNotEmpty) {
        query = query.ilike('full_name', '%${search.trim()}%');
      }
      final rows = await query.order('created_at', ascending: false).limit(300);
      return rows.where((row) {
        final roles = (row['user_roles'] as List<dynamic>?) ?? const [];
        return !roles
            .any((r) => r['role'] == 'admin' || r['role'] == 'super_admin');
      }).toList();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<DriverDocument>> documentsFor(String driverId) async {
    final rows = await _client
        .from('driver_documents')
        .select()
        .eq('driver_id', driverId)
        .order('created_at', ascending: false);
    return rows.map(DriverDocument.fromJson).toList();
  }

  Future<List<Vehicle>> vehiclesFor(String driverId) async {
    final rows =
        await _client.from('vehicles').select().eq('driver_id', driverId);
    return rows.map(Vehicle.fromJson).toList();
  }

  Future<List<DriverEarning>> earningsFor(String driverId) async {
    final rows = await _client
        .from('driver_earnings')
        .select()
        .eq('driver_id', driverId)
        .order('earned_at', ascending: false)
        .limit(50);
    return rows.map(DriverEarning.fromJson).toList();
  }

  Future<void> reviewDocument(
    String documentId, {
    required bool approve,
    String? reason,
  }) async {
    try {
      await _client.rpc<void>('admin_review_document', params: {
        'p_document_id': documentId,
        'p_status': approve ? 'approved' : 'rejected',
        'p_reason': reason,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> setDriverStatus(
    String driverId,
    DriverStatus status, {
    String? reason,
  }) async {
    try {
      await _client.rpc<void>('admin_set_driver_status', params: {
        'p_driver_id': driverId,
        'p_status': status.wire,
        'p_reason': reason,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> verifyVehicle(String vehicleId, bool verified) async {
    try {
      await _client.rpc<void>('admin_verify_vehicle', params: {
        'p_vehicle_id': vehicleId,
        'p_verified': verified,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> suspendRider(String userId, bool suspended,
      {String? reason}) async {
    try {
      await _client.rpc<void>('admin_suspend_rider', params: {
        'p_user_id': userId,
        'p_suspended': suspended,
        'p_reason': reason,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<Map<String, dynamic>>> bookings({List<String>? statuses}) async {
    try {
      var query = _client.from('v_booking_detail').select();
      if (statuses != null && statuses.isNotEmpty) {
        query = query.inFilter('status', statuses);
      }
      final rows =
          await query.order('requested_at', ascending: false).limit(200);
      return rows.cast<Map<String, dynamic>>();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<Map<String, dynamic>>> liveDrivers() async {
    final rows = await _client
        .from('v_live_drivers')
        .select()
        .order('location_at', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> assignDriver(String bookingId, String driverId) async {
    try {
      await _client.rpc<void>('admin_assign_driver', params: {
        'p_booking_id': bookingId,
        'p_driver_id': driverId,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> cancelBooking(String bookingId, {String? reason}) async {
    try {
      await _client.rpc<void>('cancel_booking', params: {
        'p_booking_id': bookingId,
        'p_reason': reason ?? 'Cancelled by operations',
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<SlideService>> services() async {
    final rows = await _client.from('services').select().order('sort_order');
    return rows.map(SlideService.fromJson).toList();
  }

  Future<List<PricingRule>> pricing() async {
    final rows = await _client
        .from('pricing_rules')
        .select()
        .isFilter('effective_to', null)
        .order('effective_from', ascending: false);
    return rows.map(PricingRule.fromJson).toList();
  }

  Future<void> upsertPricingRule({
    required String serviceId,
    required num baseFare,
    required num perKmRate,
    required num minimumFare,
    num? maximumDistanceKm,
    String? notes,
  }) async {
    try {
      await _client.rpc<void>('admin_upsert_pricing_rule', params: {
        'p_service_id': serviceId,
        'p_base_fare': baseFare,
        'p_per_km_rate': perKmRate,
        'p_minimum_fare': minimumFare,
        'p_maximum_distance_km': maximumDistanceKm,
        'p_notes': notes,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<PlatformSettings> settings() async {
    final rows = await _client.from('platform_settings').select();
    return PlatformSettings.fromRows(rows.cast<Map<String, dynamic>>());
  }

  Future<void> updateSetting(String key, Object? value) async {
    try {
      await _client.rpc<void>('admin_update_setting', params: {
        'p_key': key,
        'p_value': value,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<List<Payment>> payments() async {
    final rows = await _client
        .from('payments')
        .select()
        .order('created_at', ascending: false)
        .limit(200);
    return rows.map(Payment.fromJson).toList();
  }

  Future<List<DriverEarning>> earnings() async {
    final rows = await _client
        .from('driver_earnings')
        .select()
        .order('earned_at', ascending: false)
        .limit(200);
    return rows.map(DriverEarning.fromJson).toList();
  }

  Future<List<Map<String, dynamic>>> auditLogs({int limit = 200}) async {
    final rows = await _client
        .from('administrator_audit_logs')
        .select()
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> commissionSettings() async {
    final rows = await _client
        .from('commission_settings')
        .select()
        .order('effective_from', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> currencies() async {
    final rows = await _client.from('currencies').select().order('code');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<ServiceArea>> areas() async {
    final rows = await _client.from('service_areas').select().order('name');
    return rows.map(ServiceArea.fromJson).toList();
  }

  Future<void> grantRole(String userId, String role) async {
    try {
      await _client.rpc<void>('admin_grant_role', params: {
        'p_user_id': userId,
        'p_role': role,
      });
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<String?> signedDocumentUrl(String storagePath) async {
    try {
      return await _client.storage
          .from('driver-documents')
          .createSignedUrl(storagePath, 3600);
    } catch (_) {
      return null;
    }
  }
}
