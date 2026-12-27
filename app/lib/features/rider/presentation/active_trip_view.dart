import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/enums.dart';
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
import '../state/rider_home_controller.dart';

class ActiveTripView extends ConsumerStatefulWidget {
  const ActiveTripView({
    super.key,
    required this.detail,
    this.embedded = false,
  });

  final BookingDetail detail;
  final bool embedded;

  @override
  ConsumerState<ActiveTripView> createState() => _ActiveTripViewState();
}

class _ActiveTripViewState extends ConsumerState<ActiveTripView> {
  int _stars = 0;
  bool _submittingRating = false;
  bool _rated = false;
  String? _error;

  BookingDetail get detail => widget.detail;
  Booking get booking => detail.booking;

  Future<void> _cancel() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        String selected = 'Changed my mind';
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Cancel this SLIDE?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tell us why so dispatch can improve.'),
                const SizedBox(height: 12),
                for (final option in const [
                  'Changed my mind',
                  'Driver is too far',
                  'Waiting too long',
                  'Booked by mistake',
                ])
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: option,
                    groupValue: selected,
                    title: Text(option),
                    onChanged: (v) => setDialogState(() => selected = v!),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Keep ride'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(selected),
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                child: const Text('Cancel ride'),
              ),
            ],
          ),
        );
      },
    );
    if (reason == null) return;
    try {
      await ref
          .read(riderRepositoryProvider)
          .cancelBooking(booking.id, reason: reason);
      ref.invalidate(activeBookingProvider);
      ref.invalidate(bookingHistoryProvider);
    } on AppFailure catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _rate() async {
    if (_stars < 1) return;
    setState(() {
      _submittingRating = true;
      _error = null;
    });
    try {
      await ref.read(riderRepositoryProvider).submitRating(
            bookingId: booking.id,
            stars: _stars,
          );
      if (mounted) setState(() => _rated = true);
    } on AppFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submittingRating = false);
    }
  }

  void _dismiss() {
    ref.read(dismissedBookingProvider.notifier).update(
          (ids) => {...ids, booking.id},
        );
    ref.read(riderHomeProvider.notifier).reset();
    ref.invalidate(activeBookingProvider);
    ref.invalidate(bookingHistoryProvider);
    if (!widget.embedded && mounted) context.go('/rider');
  }

  Future<void> _call(String? phone) async {
    if (phone == null || phone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No phone number on file.')),
      );
      return;
    }
    final uri = Uri(scheme: 'tel', path: phone.replaceAll(' ', ''));
    if (!await launchUrl(uri)) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Call $phone')));
      }
    }
  }

  Future<void> _emergency() async {
    final settings = ref.read(platformSettingsProvider).valueOrNull;
    final phone = settings?.emergencyPhone ?? '';
    if (phone.trim().isEmpty) {
      showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Emergency contact not configured'),
          content: const Text(
            'SLIDE has no safety number configured yet. Call your local '
            'emergency services directly. Administrators can set this in the '
            'admin console under Settings → Emergency contact.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    await _call(phone);
  }

  @override
  Widget build(BuildContext context) {
    final driverId = detail.driverId;
    final driverPoint = driverId == null
        ? null
        : ref.watch(driverLocationProvider(driverId)).valueOrNull;

    final body = booking.status.isTerminal
        ? _terminalBody(context)
        : _activeBody(context, driverPoint);

    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: Text(booking.reference),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
        ),
        actions: [
          IconButton(
            tooltip: 'Safety',
            onPressed: _emergency,
            icon: const Icon(Icons.health_and_safety_outlined),
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _activeBody(BuildContext context, LatLng? driverPoint) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Expanded(
          flex: 5,
          child: SlideMap(
            centre: driverPoint ?? LatLng(booking.pickupLat, booking.pickupLng),
            zoom: 14.5,
            rounded: 0,
            markers: [
              MapMarkerSpec(
                point: LatLng(booking.pickupLat, booking.pickupLng),
                child: const PickupPin(),
                height: 56,
                width: 60,
              ),
              MapMarkerSpec(
                point: LatLng(booking.dropoffLat, booking.dropoffLng),
                child: const DropoffPin(),
                height: 56,
                width: 60,
              ),
              if (driverPoint != null)
                MapMarkerSpec(
                  point: driverPoint,
                  child: const DriverPin(),
                  width: 38,
                  height: 38,
                ),
            ],
            route: [
              LatLng(booking.pickupLat, booking.pickupLng),
              LatLng(booking.dropoffLat, booking.dropoffLng),
            ],
          ),
        ),
        Expanded(
          flex: 6,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            children: [
              Row(
                children: [
                  StatusPill.booking(booking.status),
                  const Spacer(),
                  Text(booking.reference, style: text.bodySmall),
                ],
              ),
              const SizedBox(height: 14),
              Text(_headline(booking.status), style: text.headlineMedium),
              const SizedBox(height: 4),
              Text(_subline(booking.status), style: text.bodyMedium),
              const SizedBox(height: 18),
              if (detail.driverId != null) _driverCard(context),
              const SizedBox(height: 16),
              _TripTimeline(status: booking.status),
              const SizedBox(height: 18),
              _TripSummary(detail: detail),
              if (_error != null) ...[
                const SizedBox(height: 14),
                InlineError(_error!),
              ],
              const SizedBox(height: 18),
              if (booking.status.canRiderCancel)
                SlideButton(
                  label: 'Cancel SLIDE',
                  variant: SlideButtonVariant.secondary,
                  onPressed: _cancel,
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SlideButton(
                      label: 'Call driver',
                      variant: SlideButtonVariant.secondary,
                      icon: Icons.call_outlined,
                      onPressed: () => _call(detail.driverPhone),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SlideButton(
                      label: 'Safety',
                      variant: SlideButtonVariant.secondary,
                      icon: Icons.health_and_safety_outlined,
                      onPressed: _emergency,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _terminalBody(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final completed = booking.status == BookingStatus.completed;
    final payment = ref.watch(bookingPaymentProvider(booking.id)).valueOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: completed ? AppColors.lime : AppColors.surfaceHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(
              completed ? Icons.check_rounded : Icons.close_rounded,
              size: 34,
              color: completed ? AppColors.black : AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          completed ? 'You arrived.' : 'SLIDE cancelled',
          textAlign: TextAlign.center,
          style: text.headlineLarge,
        ),
        const SizedBox(height: 6),
        Text(
          completed
              ? 'Thanks for sliding with SLIDE.'
              : 'No fare was charged for this booking.',
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        const SizedBox(height: 24),
        SlideCard(
          child: Column(
            children: [
              _KeyValue('Reference', booking.reference),
              _KeyValue(
                  'Route',
                  '${detail.booking.pickupAddress ?? 'Pickup'} → '
                      '${detail.booking.dropoffAddress ?? 'Drop-off'}'),
              _KeyValue('Distance', Fmt.distanceKm(booking.distanceKm)),
              if (completed)
                _KeyValue('Fare',
                    Money.format(booking.fareTotal, booking.currencyCode)),
              _KeyValue('Payment', booking.paymentMethod.label),
              if (payment != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      const Text('Status',
                          style: TextStyle(color: AppColors.textSecondary)),
                      const Spacer(),
                      StatusPill.payment(payment.status),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (completed && !_rated) ...[
          const SizedBox(height: 22),
          const SectionLabel('Rate your driver'),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  onPressed: () => setState(() => _stars = i),
                  icon: Icon(
                    i <= _stars
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    color: AppColors.lime,
                    size: 36,
                  ),
                ),
            ],
          ),
          if (_error != null) InlineError(_error!),
          SlideButton(
            label: 'Submit rating',
            loading: _submittingRating,
            onPressed: _stars > 0 ? _rate : null,
          ),
        ],
        if (_rated)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.check_circle, color: AppColors.success),
                const SizedBox(width: 8),
                Text('Rating submitted', style: text.bodyMedium),
              ],
            ),
          ),
        const SizedBox(height: 22),
        SlideButton(
          label: completed ? 'Book another SLIDE' : 'Try again',
          onPressed: _dismiss,
        ),
      ],
    );
  }

  Widget _driverCard(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SlideCard(
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: AppColors.lime,
            backgroundImage: detail.driverAvatarUrl == null
                ? null
                : NetworkImage(detail.driverAvatarUrl!),
            child: detail.driverAvatarUrl == null
                ? Text(
                    Fmt.initials(detail.driverName ?? 'D'),
                    style: const TextStyle(
                      color: AppColors.black,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(detail.driverName ?? 'Your driver',
                    style: text.titleMedium),
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(Icons.star_rounded,
                        size: 14, color: AppColors.lime),
                    const SizedBox(width: 3),
                    Text(
                      (detail.driverRating ?? 5).toStringAsFixed(1),
                      style: text.bodySmall,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        '${detail.vehicleLabel} · ${detail.vehicleColour ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              detail.vehicleRegistration ?? '—',
              style: const TextStyle(
                color: AppColors.black,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _headline(BookingStatus status) => switch (status) {
        BookingStatus.requested ||
        BookingStatus.searching =>
          'Finding your driver',
        BookingStatus.assigned => 'Driver on the way',
        BookingStatus.driverArriving => 'Your driver is close',
        BookingStatus.driverArrived => 'Your driver has arrived',
        BookingStatus.inProgress => 'On the way',
        _ => status.label,
      };

  String _subline(BookingStatus status) => switch (status) {
        BookingStatus.requested ||
        BookingStatus.searching =>
          'Matching you with a verified driver nearby.',
        BookingStatus.assigned ||
        BookingStatus.driverArriving =>
          'Meet at ${detail.booking.pickupAddress ?? 'your pickup point'}.',
        BookingStatus.driverArrived =>
          'Look for ${detail.vehicleRegistration ?? 'the vehicle'}.',
        BookingStatus.inProgress =>
          'Heading to ${detail.booking.dropoffAddress ?? 'your destination'}.',
        _ => '',
      };
}

class _TripTimeline extends StatelessWidget {
  const _TripTimeline({required this.status});

  final BookingStatus status;

  static const _steps = [
    (BookingStatus.searching, 'Requested', Icons.search),
    (
      BookingStatus.assigned,
      'Driver assigned',
      Icons.person_pin_circle_outlined
    ),
    (BookingStatus.driverArrived, 'Driver arrived', Icons.pin_drop_outlined),
    (BookingStatus.inProgress, 'Trip started', Icons.navigation_outlined),
    (BookingStatus.completed, 'Completed', Icons.flag_outlined),
  ];

  int get _index {
    final order = [
      BookingStatus.requested,
      BookingStatus.searching,
      BookingStatus.assigned,
      BookingStatus.driverArriving,
      BookingStatus.driverArrived,
      BookingStatus.inProgress,
      BookingStatus.completed,
    ];
    return order.indexOf(status);
  }

  @override
  Widget build(BuildContext context) {
    final current = _index;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < _steps.length; i++)
            _Step(
              icon: _steps[i].$3,
              label: _steps[i].$2,
              done: current >= _orderOf(_steps[i].$1),
              active: current >= _orderOf(_steps[i].$1) &&
                  (i == _steps.length - 1 ||
                      current < _orderOf(_steps[i + 1].$1)),
              last: i == _steps.length - 1,
            ),
        ],
      ),
    );
  }

  int _orderOf(BookingStatus s) {
    const order = [
      BookingStatus.requested,
      BookingStatus.searching,
      BookingStatus.assigned,
      BookingStatus.driverArriving,
      BookingStatus.driverArrived,
      BookingStatus.inProgress,
      BookingStatus.completed,
    ];
    return order.indexOf(s);
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.icon,
    required this.label,
    required this.done,
    required this.active,
    required this.last,
  });

  final IconData icon;
  final String label;
  final bool done;
  final bool active;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final color = done ? AppColors.lime : AppColors.textMuted;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Icon(icon, size: 18, color: color),
            if (!last)
              Container(
                width: 2,
                height: 18,
                color: done
                    ? AppColors.lime.withValues(alpha: 0.4)
                    : AppColors.border,
              ),
          ],
        ),
        const SizedBox(width: 12),
        Padding(
          padding: const EdgeInsets.only(top: 1, bottom: 10),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: done ? AppColors.white : AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

class _TripSummary extends StatelessWidget {
  const _TripSummary({required this.detail});

  final BookingDetail detail;

  @override
  Widget build(BuildContext context) {
    final booking = detail.booking;
    return SlideCard(
      child: Column(
        children: [
          _KeyValue('Pickup', booking.pickupAddress ?? 'Pickup point'),
          _KeyValue('Drop-off', booking.dropoffAddress ?? 'Destination'),
          _KeyValue('Distance', Fmt.distanceKm(booking.distanceKm)),
          const Divider(height: 18),
          Row(
            children: [
              const Text(
                'Confirmed fare',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              MoneyText(
                booking.fareTotal,
                currency: booking.currencyCode,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.lime,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KeyValue extends StatelessWidget {
  const _KeyValue(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, color: AppColors.white),
            ),
          ),
        ],
      ),
    );
  }
}
