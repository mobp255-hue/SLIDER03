import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/enums.dart';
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
  String? _error;
  late int _passengers;
  late PaymentMethod _method;
  Timer? _ticker;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    final state = ref.read(riderHomeProvider);
    _passengers = state.passengerCount;
    _method = state.paymentMethod;
    _remaining = widget.quote.remaining;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remaining = widget.quote.remaining);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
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
      await ref.read(riderRepositoryProvider).createBooking(
            quoteId: widget.quote.id,
            paymentMethod: _method,
            passengerCount: _passengers,
          );
      ref.invalidate(activeBookingProvider);
      ref.invalidate(bookingHistoryProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('SLIDE requested. Finding your driver…')),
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
    final enabled = ref.watch(enabledPaymentMethodsProvider);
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
            _Line('Distance (${Fmt.distanceKm(quote.distanceKm)})',
                quote.distanceFare, currency),
            if (quote.timeFare > 0)
              _Line('Time (${Fmt.duration(quote.durationMin)})', quote.timeFare,
                  currency),
            const Divider(height: 20),
            _Line('Total', quote.totalFare, currency, strong: true),
            const SizedBox(height: 18),
            const SectionLabel('Payment'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final method in PaymentMethod.values)
                  ChoiceChip(
                    selected: _method == method,
                    label: Text(
                      enabled.contains(method)
                          ? method.label
                          : '${method.label} · soon',
                    ),
                    avatar: Icon(
                      method.icon,
                      size: 16,
                      color: _method == method
                          ? AppColors.black
                          : AppColors.textSecondary,
                    ),
                    onSelected: enabled.contains(method)
                        ? (_) => setState(() => _method = method)
                        : null,
                  ),
              ],
            ),
            if (_method.isDigital) ...[
              const SizedBox(height: 8),
              Text(
                'You will receive a payment request from the provider. SLIDE '
                'only releases the trip once the payment is verified on the server.',
                style: text.bodySmall,
              ),
            ],
            if (widget.service.isShared) ...[
              const SizedBox(height: 18),
              const SectionLabel('Passengers'),
              Row(
                children: [
                  _StepButton(
                    icon: Icons.remove,
                    onTap: _passengers > 1
                        ? () => setState(() => _passengers--)
                        : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Text('$_passengers', style: text.titleLarge),
                  ),
                  _StepButton(
                    icon: Icons.add,
                    onTap: _passengers < widget.service.maxPassengers
                        ? () => setState(() => _passengers++)
                        : null,
                  ),
                  const Spacer(),
                  Text(
                    'Max ${widget.service.maxPassengers}',
                    style: text.bodySmall,
                  ),
                ],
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
                  const Icon(Icons.timer_outlined,
                      size: 14, color: AppColors.textMuted),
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
              label: 'Confirm SLIDE',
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
                  child: Text(pickup,
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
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
                  child: Text(dropoff,
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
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

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceHigh,
      shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            icon,
            size: 18,
            color: onTap == null ? AppColors.textMuted : AppColors.white,
          ),
        ),
      ),
    );
  }
}
