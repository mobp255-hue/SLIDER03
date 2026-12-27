import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/driver.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/slide_map.dart';
import '../../../core/widgets/status_pill.dart';
import '../../auth/state/auth_state.dart';
import '../../rider/state/rider_home_controller.dart';
import '../data/driver_repository.dart';
import '../state/driver_state.dart';

class DriverDashboardScreen extends ConsumerStatefulWidget {
  const DriverDashboardScreen({super.key});

  @override
  ConsumerState<DriverDashboardScreen> createState() =>
      _DriverDashboardScreenState();
}

class _DriverDashboardScreenState extends ConsumerState<DriverDashboardScreen> {
  bool _toggling = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // The profile provider is asynchronous. Await its first value rather than
    // reading valueOrNull immediately (which is commonly still null on launch).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_resumeOnlineDriver());
    });
  }

  Future<void> _resumeOnlineDriver() async {
    if (!mounted) return;
    try {
      final driver = await ref.read(myDriverProvider.future);
      if (!mounted || driver?.isOnline != true || _toggling) return;
      setState(() => _toggling = true);
      final repository = ref.read(driverRepositoryProvider);
      final pump = ref.read(driverLocationPumpProvider);
      final locationService = ref.read(locationServiceProvider);
      try {
        final allowed = await locationService.ensureDriverTrackingPermission();
        if (!mounted || !repository.isCurrentSession) return;
        if (!allowed) {
          throw const AppFailure('Allow precise location before going online.');
        }
        final fix = await locationService.current(highAccuracy: true);
        if (!mounted || !repository.isCurrentSession) return;
        if (fix.isApproximate) {
          throw const AppFailure('Precise GPS is unavailable. Try again.');
        }
        await repository.updateLocation(fix.point);
        if (mounted && repository.isCurrentSession) pump.start();
      } catch (e) {
        // An online driver without a valid location must not keep tracking.
        pump.stop();
        try {
          if (repository.isCurrentSession) await repository.setOnline(false);
        } catch (_) {
          // The server's existing GPS freshness window prevents stale dispatch.
        }
        if (mounted && repository.isCurrentSession) {
          ref.invalidate(myDriverProvider);
          setState(() => _error = AppFailure.from(e).message);
        }
      } finally {
        if (mounted) setState(() => _toggling = false);
      }
    } catch (_) {
      // The dashboard's provider error state remains visible.
    }
  }

  Future<void> _toggleOnline(bool online) async {
    if (_toggling || !mounted) return;
    setState(() {
      _toggling = true;
      _error = null;
    });
    final repository = ref.read(driverRepositoryProvider);
    final pump = ref.read(driverLocationPumpProvider);
    try {
      if (online) {
        final locationService = ref.read(locationServiceProvider);
        if (!await locationService.ensureDriverTrackingPermission()) {
          throw const AppFailure(
            'Allow location access while you are online. On iPhone, set SLIDE location to Always in Settings; on Android, allow precise location.',
            code: 'LOCATION_PERMISSION_REQUIRED',
          );
        }
        if (!mounted || !repository.isCurrentSession) return;
        final fix = await locationService.current(highAccuracy: true);
        if (!mounted || !repository.isCurrentSession) return;
        if (fix.isApproximate) {
          throw const AppFailure(
            'Precise GPS is unavailable. Turn on device location and try again.',
            code: 'PRECISE_LOCATION_REQUIRED',
          );
        }
        await repository.setOnline(true);
        try {
          await repository.updateLocation(fix.point);
          if (mounted && repository.isCurrentSession) pump.start();
        } catch (_) {
          if (repository.isCurrentSession) await repository.setOnline(false);
          rethrow;
        }
      } else {
        // Respect the local privacy choice even if the remote write fails.
        pump.stop();
        await repository.setOnline(false);
      }
      if (!mounted || !repository.isCurrentSession) return;
      ref.invalidate(myDriverProvider);
      ref.invalidate(driverOffersProvider);
    } catch (e) {
      if (mounted) {
        setState(() => _error = online
            ? AppFailure.from(e).message
            : 'Location sharing stopped. Could not confirm offline status on the server. Reconnect and try again.');
      }
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final driverAsync = ref.watch(myDriverProvider);
    final driver = driverAsync.valueOrNull;
    final offers = ref.watch(driverOffersProvider);
    final activeTrips = ref.watch(driverActiveTripsProvider);
    final summary = ref.watch(driverEarningsSummaryProvider);
    final session = ref.watch(sessionProvider).valueOrNull;
    final text = Theme.of(context).textTheme;
    final location = driver?.isOnline == true
        ? ref.watch(currentLocationProvider).valueOrNull
        : null;
    final areas = ref.watch(serviceAreasProvider).valueOrNull ?? const [];
    LatLng centre = const LatLng(-22.2167, 30);
    for (final area in areas) {
      if (area.id == driver?.serviceAreaId) {
        centre = LatLng(area.centreLat, area.centreLng);
      }
    }

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(myDriverProvider);
        ref.invalidate(driverOffersProvider);
        ref.invalidate(driverActiveTripsProvider);
        ref.invalidate(driverEarningsProvider);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Good ${_partOfDay()},', style: text.bodySmall),
                    Text(
                      (driver?.displayName ??
                              session?.profile.displayName ??
                              'Driver')
                          .split(' ')
                          .first,
                      style: text.headlineLarge,
                    ),
                  ],
                ),
              ),
              if (driver != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Text(
                        driver.isOnline ? 'Online' : 'Offline',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: driver.isOnline
                              ? AppColors.lime
                              : AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _toggling
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Switch(
                              value: driver.isOnline,
                              onChanged: _toggleOnline,
                            ),
                    ],
                  ),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            InlineError(_error!),
          ],
          const SizedBox(height: 16),
          _EarningsStrip(summary: summary),
          const SizedBox(height: 20),
          if (driver != null && driver.isOnline) ...[
            const SectionLabel('Incoming requests'),
            offers.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LinearProgressIndicator(minHeight: 2),
              ),
              error: (e, _) => InlineError(AppFailure.from(e).message),
              data: (list) {
                if (list.isEmpty) {
                  return SlideCard(
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Waiting for a SLIDE',
                                style: text.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Stay online. Requests appear here instantly.',
                                style: text.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final offer in list)
                      DriverOfferCard(
                        key: ValueKey(offer.detail.booking.id),
                        offer: offer,
                        onAccept: () => _accept(offer.detail.booking.id),
                        onDecline: () => _decline(offer.detail.booking.id),
                      ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 20),
          const SectionLabel('Active trips'),
          activeTrips.when(
            loading: () => const SizedBox.shrink(),
            error: (e, _) => InlineError(AppFailure.from(e).message),
            data: (list) {
              if (list.isEmpty) {
                return Text(
                  'No active trip. You are available.',
                  style: text.bodySmall,
                );
              }
              return Column(
                children: [
                  for (final trip in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ActiveTripCard(detail: trip),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          const SectionLabel('Your area'),
          SlideMap(
            centre: location != null && !location.isApproximate
                ? location.point
                : centre,
            zoom: 13.5,
            height: 170,
            markers: [
              if (location != null && !location.isApproximate)
                MapMarkerSpec(
                  point: location.point,
                  child: const DriverPin(),
                  width: 38,
                  height: 38,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            driver?.isOnline == true
                ? 'SLIDE uses your location while online for nearby ride matching and trip tracking. Go offline to stop sharing.'
                : 'You are offline. SLIDE does not publish your GPS location.',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }

  Future<void> _accept(String bookingId) async {
    try {
      await ref.read(driverRepositoryProvider).accept(bookingId);
      ref.invalidate(driverOffersProvider);
      ref.invalidate(driverActiveTripsProvider);
      ref.invalidate(myDriverProvider);
      if (mounted) await context.push('/driver/trip/$bookingId');
    } on AppFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _decline(String bookingId) async {
    try {
      await ref.read(driverRepositoryProvider).reject(bookingId);
      ref.invalidate(driverOffersProvider);
    } on AppFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  String _partOfDay() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'morning';
    if (hour < 17) return 'afternoon';
    return 'evening';
  }
}

class _EarningsStrip extends StatelessWidget {
  const _EarningsStrip({required this.summary});

  final EarningsSummary summary;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _Metric(
            label: 'Today',
            value: Money.compact(summary.today, summary.currencyCode),
            highlight: true,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _Metric(
            label: 'This week',
            value: Money.compact(summary.week, summary.currencyCode),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _Metric(label: 'Trips', value: '${summary.tripCount}'),
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: highlight ? AppColors.lime : AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight ? AppColors.lime : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
              color: highlight
                  ? AppColors.black.withValues(alpha: 0.65)
                  : AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: highlight ? AppColors.black : AppColors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DriverOfferCard extends StatefulWidget {
  const DriverOfferCard({
    super.key,
    required this.offer,
    required this.onAccept,
    required this.onDecline,
  });

  final DriverOffer offer;
  final Future<void> Function() onAccept;
  final Future<void> Function() onDecline;

  @override
  State<DriverOfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends State<DriverOfferCard> {
  Timer? _timer;
  late Duration _remaining;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _remaining = widget.offer.remaining;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remaining = widget.offer.remaining);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _respond(Future<void> Function() response) async {
    if (_busy || _remaining == Duration.zero) return;
    setState(() => _busy = true);
    try {
      await response();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final booking = widget.offer.detail.booking;
    final expired = _remaining == Duration.zero;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.lime.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                Money.format(booking.fareTotal, booking.currencyCode),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppColors.lime,
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: booking.paymentMethod.label,
                tone: StatusTone.neutral,
                icon: booking.paymentMethod.icon,
              ),
              const Spacer(),
              Text(
                expired ? 'Expired' : '${_remaining.inSeconds}s',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: expired ? AppColors.danger : AppColors.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${booking.pickupAddress ?? 'Pickup'} → ${booking.dropoffAddress ?? 'Drop-off'}',
            style: text.titleMedium,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            '${Fmt.distanceKm(booking.distanceKm)} trip · '
            '${booking.passengerCount} passenger${booking.passengerCount == 1 ? '' : 's'}'
            '${widget.offer.distanceKm == null ? '' : ' · ${Fmt.distanceKm(widget.offer.distanceKm!)} to pickup'}',
            style: text.bodySmall,
          ),
          if (booking.luggageRequired) ...[
            const SizedBox(height: 5),
            Text(
              'Luggage: ${booking.luggagePieces} piece(s) · ${booking.luggageWeightKg?.toStringAsFixed(1) ?? 'Weight not provided'} kg total',
              style: text.bodySmall?.copyWith(color: AppColors.warning),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SlideButton(
                  label: 'Accept',
                  loading: _busy,
                  onPressed:
                      expired || _busy ? null : () => _respond(widget.onAccept),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SlideButton(
                  label: 'Decline',
                  variant: SlideButtonVariant.secondary,
                  onPressed: expired || _busy
                      ? null
                      : () => _respond(widget.onDecline),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveTripCard extends StatelessWidget {
  const _ActiveTripCard({required this.detail});

  final BookingDetail detail;

  @override
  Widget build(BuildContext context) {
    final booking = detail.booking;
    return SlideCard(
      onTap: () => context.push('/driver/trip/${booking.id}'),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    StatusPill.booking(booking.status),
                    const SizedBox(width: 8),
                    Text(
                      booking.reference,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${booking.pickupAddress ?? 'Pickup'} → ${booking.dropoffAddress ?? 'Drop-off'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${detail.riderName ?? 'Rider'} · ${Money.format(booking.fareTotal, booking.currencyCode)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textMuted),
        ],
      ),
    );
  }
}
