import 'enums.dart';

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.createdAt,
    this.body,
    this.data = const {},
    this.readAt,
  });

  final String id;
  final String type;
  final String title;
  final String? body;
  final Map<String, dynamic> data;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get isUnread => readAt == null;

  factory NotificationItem.fromJson(Map<String, dynamic> json) =>
      NotificationItem(
        id: json['id'] as String,
        type: (json['type'] as String?) ?? 'general',
        title: (json['title'] as String?) ?? '',
        body: json['body'] as String?,
        data: (json['data'] as Map<String, dynamic>?) ?? const {},
        readAt: DateTime.tryParse((json['read_at'] as String?) ?? ''),
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class PlatformSettings {
  const PlatformSettings({
    required this.dispatchMode,
    required this.dispatchRadiusKm,
    required this.acceptTimeoutSeconds,
    required this.fareQuoteTtlSeconds,
    required this.commissionMaxPercent,
    required this.emergencyLabel,
    required this.emergencyPhone,
    required this.paymentProviders,
    this.launchDate,
  });

  final String dispatchMode;
  final num dispatchRadiusKm;
  final int acceptTimeoutSeconds;
  final int fareQuoteTtlSeconds;
  final num commissionMaxPercent;
  final String emergencyLabel;
  final String emergencyPhone;
  final Map<String, dynamic> paymentProviders;
  final DateTime? launchDate;

  static const defaults = PlatformSettings(
    dispatchMode: 'auto_nearest',
    dispatchRadiusKm: 10,
    acceptTimeoutSeconds: 30,
    fareQuoteTtlSeconds: 300,
    commissionMaxPercent: 5,
    emergencyLabel: 'SLIDE Safety',
    emergencyPhone: '',
    paymentProviders: {},
  );

  bool providerEnabled(String provider) =>
      (paymentProviders[provider] as Map<String, dynamic>?)?['enabled'] == true;

  String? providerDisabledReason(String provider) =>
      (paymentProviders[provider] as Map<String, dynamic>?)?['reason']
          as String?;

  factory PlatformSettings.fromRows(List<Map<String, dynamic>> rows) {
    final map = <String, dynamic>{
      for (final row in rows) row['key'] as String: row['value'],
    };

    String str(String key, String fallback) {
      final value = map[key];
      if (value == null) return fallback;
      return value is String ? value : value.toString();
    }

    num numOf(String key, num fallback) {
      final value = map[key];
      if (value is num) return value;
      return num.tryParse(value?.toString() ?? '') ?? fallback;
    }

    Map<String, dynamic> obj(String key) {
      final value = map[key];
      return value is Map<String, dynamic> ? value : <String, dynamic>{};
    }

    final emergency = obj('emergency_contact');
    return PlatformSettings(
      dispatchMode: str('dispatch_mode', 'auto_nearest'),
      dispatchRadiusKm: numOf('dispatch_radius_km', 10),
      acceptTimeoutSeconds:
          numOf('dispatch_accept_timeout_seconds', 30).toInt(),
      fareQuoteTtlSeconds: numOf('fare_quote_ttl_seconds', 300).toInt(),
      commissionMaxPercent: numOf('commission_max_percent', 5),
      emergencyLabel: (emergency['label'] as String?) ?? 'SLIDE Safety',
      emergencyPhone: (emergency['phone'] as String?) ?? '',
      paymentProviders: obj('payments'),
      launchDate: DateTime.tryParse(str('platform_launch_date', '')),
    );
  }
}

class AdminOverview {
  const AdminOverview({
    required this.totalUsers,
    required this.totalRiders,
    required this.registeredDrivers,
    required this.approvedDrivers,
    required this.pendingDrivers,
    required this.onlineDrivers,
    required this.activeBookings,
    required this.completedBookings,
    required this.cancelledBookings,
    required this.failedDispatches,
    required this.completedRevenueZar,
    required this.driverNetZar,
  });

  final int totalUsers;
  final int totalRiders;
  final int registeredDrivers;
  final int approvedDrivers;
  final int pendingDrivers;
  final int onlineDrivers;
  final int activeBookings;
  final int completedBookings;
  final int cancelledBookings;
  final int failedDispatches;
  final num completedRevenueZar;
  final num driverNetZar;

  static const empty = AdminOverview(
    totalUsers: 0,
    totalRiders: 0,
    registeredDrivers: 0,
    approvedDrivers: 0,
    pendingDrivers: 0,
    onlineDrivers: 0,
    activeBookings: 0,
    completedBookings: 0,
    cancelledBookings: 0,
    failedDispatches: 0,
    completedRevenueZar: 0,
    driverNetZar: 0,
  );

  factory AdminOverview.fromJson(Map<String, dynamic> json) => AdminOverview(
        totalUsers: (json['total_users'] as num?)?.toInt() ?? 0,
        totalRiders: (json['total_riders'] as num?)?.toInt() ?? 0,
        registeredDrivers: (json['registered_drivers'] as num?)?.toInt() ?? 0,
        approvedDrivers: (json['approved_drivers'] as num?)?.toInt() ?? 0,
        pendingDrivers: (json['pending_drivers'] as num?)?.toInt() ?? 0,
        onlineDrivers: (json['online_drivers'] as num?)?.toInt() ?? 0,
        activeBookings: (json['active_bookings'] as num?)?.toInt() ?? 0,
        completedBookings: (json['completed_bookings'] as num?)?.toInt() ?? 0,
        cancelledBookings: (json['cancelled_bookings'] as num?)?.toInt() ?? 0,
        failedDispatches: (json['failed_dispatches'] as num?)?.toInt() ?? 0,
        completedRevenueZar: (json['completed_revenue_zar'] as num?) ?? 0,
        driverNetZar: (json['driver_net_zar'] as num?) ?? 0,
      );
}

class LiveDriver {
  const LiveDriver({
    required this.id,
    required this.fullName,
    required this.status,
    required this.isOnline,
    required this.isAvailable,
    required this.ratingAvg,
    required this.completedTrips,
    this.phone,
    this.lat,
    this.lng,
    this.locationAt,
    this.vehicleLabel,
    this.registration,
  });

  final String id;
  final String fullName;
  final DriverStatus status;
  final bool isOnline;
  final bool isAvailable;
  final num ratingAvg;
  final int completedTrips;
  final String? phone;
  final double? lat;
  final double? lng;
  final DateTime? locationAt;
  final String? vehicleLabel;
  final String? registration;

  bool get hasLocation => lat != null && lng != null;

  factory LiveDriver.fromJson(Map<String, dynamic> json) {
    final make = (json['make'] as String?) ?? '';
    final model = (json['model'] as String?) ?? '';
    final label = '$make $model'.trim();
    return LiveDriver(
      id: json['id'] as String,
      fullName: (json['full_name'] as String?) ?? '',
      status: DriverStatus.fromWire(json['status'] as String?),
      isOnline: (json['is_online'] as bool?) ?? false,
      isAvailable: (json['is_available'] as bool?) ?? false,
      ratingAvg: (json['rating_avg'] as num?) ?? 5,
      completedTrips: (json['completed_trips'] as num?)?.toInt() ?? 0,
      phone: json['phone'] as String?,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      locationAt: DateTime.tryParse((json['location_at'] as String?) ?? ''),
      vehicleLabel: label.isEmpty ? null : label,
      registration: json['registration'] as String?,
    );
  }
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.action,
    required this.entityType,
    required this.createdAt,
    this.actorEmail,
    this.entityId,
    this.after,
  });

  final int id;
  final String action;
  final String entityType;
  final String? entityId;
  final String? actorEmail;
  final Map<String, dynamic>? after;
  final DateTime createdAt;

  factory AuditEntry.fromJson(Map<String, dynamic> json) => AuditEntry(
        id: (json['id'] as num).toInt(),
        action: (json['action'] as String?) ?? '',
        entityType: (json['entity_type'] as String?) ?? '',
        entityId: json['entity_id'] as String?,
        actorEmail: json['actor_email'] as String?,
        after: json['after_data'] as Map<String, dynamic>?,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}
