import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/enums.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/money_text.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/slide_map.dart';
import '../../../core/widgets/status_pill.dart';
import '../state/driver_state.dart';

class DriverTripView extends ConsumerStatefulWidget {
  const DriverTripView({super.key, required this.detail});

  final BookingDetail detail;

  @override
  ConsumerState<DriverTripView> createState() => _DriverTripViewState();
}

class _DriverTripViewState extends ConsumerState<DriverTripView> {
  bool _busy = false;
  String? _error;

  BookingDetail get detail => widget.detail;
  Booking get booking => detail.booking;

  Future<void> _run(Future<void> Function() action,
      {bool popOnSuccess = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(driverTripProvider(booking.id));
      ref.invalidate(driverActiveTripsProvider);
      ref.invalidate(driverOffersProvider);
      ref.invalidate(driverEarningsProvider);
      ref.invalidate(myDriverProvider);
      if (popOnSuccess && mounted) {
        Navigator.of(context).maybePop();
      }
    } on AppFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _navigateTo(LatLng point) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${point.latitude},${point.longitude}&travelmode=driving',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Could not open maps for ${point.latitude}, ${point.longitude}')),
        );
      }
    }
  }

  Future<void> _call(String? phone) async {
    if (phone == null || phone.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No phone number is available.')),
        );
      }
      return;
    }
    final uri = Uri(
      scheme: 'tel',
      path: phone.replaceAll(RegExp(r'[^+0-9]'), ''),
    );
    try {
      final launched = await launchUrl(uri);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the phone dialler.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not start the call.')),
        );
      }
    }
  }

  Future<void> _complete() async {
    final cash = booking.paymentMethod == PaymentMethod.cash;
    final controller =
        TextEditingController(text: booking.fareTotal.toStringAsFixed(2));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(cash ? 'Collect cash' : 'Complete trip'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (cash) ...[
              Text(
                'Collect ${Money.format(booking.fareTotal, booking.currencyCode)} '
                'from the rider before completing.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Cash collected'),
              ),
              const SizedBox(height: 8),
              const Text(
                'The recorded amount must match the confirmed fare.',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ] else
              Text(
                'The rider pays by ${booking.paymentMethod.label}. SLIDE will '
                'create a payment record and release your earnings after the '
                'provider confirms it.',
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not yet'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(cash ? 'Confirm collected' : 'Complete'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      controller.dispose();
      return;
    }
    final amount = cash ? num.tryParse(controller.text.trim()) : null;
    controller.dispose();
    if (cash && amount == null) {
      setState(() => _error = 'Enter the cash amount collected.');
      return;
    }
    await _run(
      () => ref.read(driverRepositoryProvider).completeTrip(
            booking.id,
            cashAmount: amount,
          ),
      popOnSuccess: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final live =
        ref.watch(driverTripProvider(booking.id)).valueOrNull ?? detail;
    final passengers = live.isShared
        ? ref.watch(driverSharedPassengersProvider(booking.id)).valueOrNull
        : null;
    final pickup = LatLng(booking.pickupLat, booking.pickupLng);
    final dropoff = LatLng(booking.dropoffLat, booking.dropoffLng);
    final driverLocation =
        ref.watch(currentLocationProvider).valueOrNull?.point;

    return Scaffold(
      appBar: AppBar(
        title: Text(booking.reference),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/driver'),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(driverTripProvider(booking.id)),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          SlideMap(
            centre: driverLocation ?? pickup,
            zoom: 14.2,
            rounded: 0,
            height: 230,
            markers: [
              MapMarkerSpec(
                point: pickup,
                child: const PickupPin(),
                width: 60,
                height: 56,
              ),
              MapMarkerSpec(
                point: dropoff,
                child: const DropoffPin(),
                width: 60,
                height: 56,
              ),
              if (driverLocation != null)
                MapMarkerSpec(
                  point: driverLocation,
                  child: const DriverPin(),
                  width: 38,
                  height: 38,
                ),
            ],
            route: [pickup, dropoff],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    StatusPill.booking(live.booking.status),
                    const Spacer(),
                    StatusPill(
                      label: booking.paymentMethod.label,
                      tone: StatusTone.neutral,
                      icon: booking.paymentMethod.icon,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(_headline(live.booking.status),
                    style: text.headlineMedium),
                const SizedBox(height: 16),
                SlideCard(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: AppColors.surfaceHigh,
                            child: Text(
                              Fmt.initials(live.riderName ?? 'R'),
                              style: const TextStyle(
                                color: AppColors.lime,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(live.riderName ?? 'Rider',
                                    style: text.titleMedium),
                                Text(
                                  '${booking.passengerCount} passenger${booking.passengerCount == 1 ? '' : 's'}',
                                  style: text.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _call(live.riderPhone),
                            icon: const Icon(Icons.call_outlined,
                                color: AppColors.lime),
                          ),
                        ],
                      ),
                      const Divider(height: 20),
                      _RouteLine(
                        icon: Icons.trip_origin,
                        label: 'Pickup',
                        value: booking.pickupAddress ?? 'Pickup point',
                        trailing: TextButton(
                          onPressed: () => _navigateTo(pickup),
                          child: const Text('Navigate'),
                        ),
                      ),
                      _RouteLine(
                        icon: Icons.place,
                        label: 'Drop-off',
                        value: booking.dropoffAddress ?? 'Destination',
                        trailing: TextButton(
                          onPressed: () => _navigateTo(dropoff),
                          child: const Text('Navigate'),
                        ),
                      ),
                      const Divider(height: 20),
                      Row(
                        children: [
                          Text('Fare (fixed)', style: text.bodySmall),
                          const Spacer(),
                          MoneyText(
                            booking.fareTotal,
                            currency: booking.currencyCode,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.lime,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'Set by SLIDE · cannot be edited',
                          style: text.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                if (passengers != null && passengers.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const SectionLabel('Shared passengers'),
                  SlideCard(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Column(
                      children: [
                        for (final p in passengers)
                          ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 14,
                              backgroundColor: AppColors.lime,
                              child: Text(
                                '${p.seat}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.black,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            title: Text(p.riderName ?? 'Passenger ${p.seat}'),
                            subtitle: Text(p.dropoff ?? 'Drop-off'),
                            trailing: StatusPill(
                              label: p.status,
                              tone: StatusTone.neutral,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  InlineError(_error!),
                ],
                const SizedBox(height: 20),
                ..._actions(live.booking.status, pickup),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _actions(BookingStatus status, LatLng pickup) {
    switch (status) {
      case BookingStatus.assigned:
      case BookingStatus.driverArriving:
        return [
          SlideButton(
            label: 'Navigate to pickup',
            icon: Icons.navigation_outlined,
            onPressed: () => _navigateTo(pickup),
          ),
          const SizedBox(height: 10),
          SlideButton(
            label: 'I have arrived',
            variant: SlideButtonVariant.secondary,
            loading: _busy,
            onPressed: () => _run(
              () => ref.read(driverRepositoryProvider).markArrived(booking.id),
            ),
          ),
        ];
      case BookingStatus.driverArrived:
        return [
          SlideButton(
            label: 'Start trip',
            icon: Icons.play_arrow,
            loading: _busy,
            onPressed: () async {
              final fix = await ref
                  .read(locationServiceProvider)
                  .current(highAccuracy: true);
              await _run(
                () => ref
                    .read(driverRepositoryProvider)
                    .startTrip(booking.id, fix.point),
              );
            },
          ),
        ];
      case BookingStatus.inProgress:
        return [
          SlideButton(
            label: booking.paymentMethod == PaymentMethod.cash
                ? 'Complete · collect cash'
                : 'Complete trip',
            icon: Icons.flag_outlined,
            loading: _busy,
            onPressed: _complete,
          ),
        ];
      default:
        return [
          SlideCard(
            child: Text(
              'This trip is ${status.label.toLowerCase()}. No action needed.',
            ),
          ),
        ];
    }
  }

  String _headline(BookingStatus status) => switch (status) {
        BookingStatus.assigned => 'Head to pickup',
        BookingStatus.driverArriving => 'Arriving at pickup',
        BookingStatus.driverArrived => 'Rider is waiting',
        BookingStatus.inProgress => 'Trip in progress',
        BookingStatus.completed => 'Trip completed',
        _ => status.label,
      };
}

class _RouteLine extends StatelessWidget {
  const _RouteLine({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.lime),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style:
                    const TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
              Text(value, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
