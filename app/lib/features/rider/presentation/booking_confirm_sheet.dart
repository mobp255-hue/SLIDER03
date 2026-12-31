import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/catalogue.dart';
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
import '../state/rider_home_controller.dart';

Future<void> showBookingConfirmSheet(
  BuildContext context,
  WidgetRef ref, {
  required SlideService service,
  required FareQuote quote,
  required String pickupLabel,
  required String dropoffLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _BookingConfirmSheet(
      service: service,
      quote: quote,
      pickupLabel: pickupLabel,
      dropoffLabel: dropoffLabel,
    ),
  );
}

class _BookingConfirmSheet extends ConsumerStatefulWidget {
  const _BookingConfirmSheet({
    required this.service,
    required this.quote,
    required this.pickupLabel,
    required this.dropoffLabel,
  });

  final SlideService service;
  final FareQuote quote;
  final String pickupLabel;
  final String dropoffLabel;

  @override
  ConsumerState<_BookingConfirmSheet> createState() =>
      _BookingConfirmSheetState();
}

class _BookingConfirmSheetState extends ConsumerState<_BookingConfirmSheet> {
  bool _busy = false;
  bool _hasLuggage = false;
  String? _error;
  late int _passengers;
  late final TextEditingController _luggagePiecesController;
  late final TextEditingController _luggageWeightController;
  Timer? _ticker;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _passengers = widget.quote.passengerCount;
    _luggagePiecesController = TextEditingController(text: '1');
    _luggageWeightController = TextEditingController();
    _remaining = widget.quote.remaining;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remaining = widget.quote.remaining);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _luggagePiecesController.dispose();
    _luggageWeightController.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_remaining == Duration.zero) {
      setState(() => _error = 'This fare quote expired. Close and try again.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final locationService = ref.read(locationServiceProvider);
      final permitted = await locationService.ensurePrecisePermission();
      if (!permitted) {
        throw const AppFailure(
          'Enable precise location to request a nearby SLIDE driver.',
          code: 'LOCATION_PERMISSION_REQUIRED',
        );
      }
      final passengerFix = await locationService.current(highAccuracy: true);
      if (passengerFix.isApproximate) {
        throw const AppFailure(
          'Your precise location is unavailable. Turn on device location and try again.',
          code: 'PRECISE_LOCATION_REQUIRED',
        );
      }
      final pieces =
          _hasLuggage ? int.tryParse(_luggagePiecesController.text.trim()) : 0;
      final weight = _hasLuggage
          ? num.tryParse(_luggageWeightController.text.trim())
          : null;
      if (_hasLuggage &&
          (pieces == null ||
              pieces < 1 ||
              pieces > 20 ||
              weight == null ||
              weight <= 0)) {
        throw const AppFailure(
          'Enter the number of luggage pieces (1–20) and the total weight in kg.',
          code: 'INVALID_LUGGAGE_DETAILS',
        );
      }
      final booking = await ref.read(riderRepositoryProvider).createBooking(
            quoteId: widget.quote.id,
            paymentMethod: PaymentMethod.cash,
            passengerCount: _passengers,
            driverChoice: false,
            luggageRequired: _hasLuggage,
            luggagePieces: pieces ?? 0,
            luggageWeightKg: weight,
          );
      ref.invalidate(activeBookingProvider);
      ref.invalidate(bookingHistoryProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(booking.status == BookingStatus.noDrivers
                ? 'No eligible drivers nearby. Please try again soon.'
                : 'Ride requested. Finding an available driver…')),
      );
    } on AppFailure catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final quote = widget.quote;
    final currency = quote.currencyCode;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.service.name, style: text.headlineMedium),
                      const SizedBox(height: 2),
                      Text(
                        '${Fmt.distanceKm(quote.distanceKm)} · ${Fmt.duration(quote.durationMin)}',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      quote.totalFare,
                      currency: currency,
                      style: text.headlineLarge?.copyWith(
                        color: AppColors.lime,
                      ),
                    ),
                    Text('CONFIRMED FARE', style: text.labelSmall),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            _RouteSummary(
              pickup: widget.pickupLabel,
              dropoff: widget.dropoffLabel,
            ),
            const SizedBox(height: 18),
            const SectionLabel('Fare breakdown'),
            _Line('Base fare', quote.baseFare, currency),
            _Line(
              'Distance (${Fmt.distanceKm(quote.distanceKm)})',
              quote.distanceFare,
              currency,
            ),
            if (quote.timeFare > 0)
              _Line(
                'Time (${Fmt.duration(quote.durationMin)})',
                quote.timeFare,
                currency,
              ),
            const Divider(height: 20),
            _Line('Total', quote.totalFare, currency, strong: true),
            const SizedBox(height: 18),
            const SectionLabel('Payment'),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.payments_outlined, color: AppColors.lime),
              title: Text('Cash'),
              subtitle: Text(
                'Pay your driver directly at the end of the trip.',
              ),
              trailing: Icon(Icons.check_circle, color: AppColors.lime),
            ),
            const SizedBox(height: 18),
            const SectionLabel('Passengers'),
            Text(
              '$_passengers ${_passengers == 1 ? 'passenger' : 'passengers'}',
              style: text.titleMedium,
            ),
            const SizedBox(height: 16),
            const SectionLabel('Luggage (optional)'),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _hasLuggage,
              activeColor: AppColors.lime,
              title: const Text('I have luggage'),
              subtitle: const Text(
                'Tell your driver how much space is needed.',
              ),
              onChanged:
                  _busy ? null : (value) => setState(() => _hasLuggage = value),
            ),
            if (_hasLuggage) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _luggagePiecesController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Number of luggage pieces',
                  hintText: 'e.g. 2',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _luggageWeightController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Total luggage weight (kg)',
                  hintText: 'e.g. 10',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Enter the combined weight of all luggage.',
                style: text.bodySmall,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              InlineError(_error!),
            ],
            const SizedBox(height: 20),
            if (_remaining > Duration.zero)
              Row(
                children: [
                  const Icon(
                    Icons.timer_outlined,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Fare held for ${_remaining.inMinutes}:'
                    '${(_remaining.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: text.bodySmall,
                  ),
                ],
              )
            else
              Text(
                'Fare quote expired. Close this sheet to refresh.',
                style: text.bodySmall?.copyWith(color: AppColors.danger),
              ),
            const SizedBox(height: 12),
            SlideButton(
              label: 'Confirm & find a driver',
              loading: _busy,
              onPressed: _remaining > Duration.zero ? _confirm : null,
            ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                'The fare cannot change after booking.',
                style: text.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({required this.pickup, required this.dropoff});

  final String pickup;
  final String dropoff;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.trip_origin, size: 14, color: AppColors.lime),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  pickup,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(left: 6),
            child: Divider(height: 14),
          ),
          Row(
            children: [
              const Icon(Icons.place, size: 14, color: AppColors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  dropoff,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.amount, this.currency, {this.strong = false});

  final String label;
  final num amount;
  final String currency;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: strong ? 15 : 13,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                color: strong ? AppColors.white : AppColors.textSecondary,
              ),
            ),
          ),
          Text(
            Money.format(amount, currency),
            style: TextStyle(
              fontSize: strong ? 15 : 13,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
              color: strong ? AppColors.lime : AppColors.white,
            ),
          ),
        ],
      ),
    );
  }
}
