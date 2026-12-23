import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/driver.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../state/rider_home_controller.dart';

/// Passenger chooses from a server-filtered list of currently eligible drivers.
/// The server revalidates the selected driver atomically before assignment.
class DriverSelectionView extends ConsumerStatefulWidget {
  const DriverSelectionView({super.key, required this.detail});

  final BookingDetail detail;

  @override
  ConsumerState<DriverSelectionView> createState() =>
      _DriverSelectionViewState();
}

class _DriverSelectionViewState extends ConsumerState<DriverSelectionView> {
  Timer? _refreshTimer;
  String? _selectingDriverId;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) {
        ref.invalidate(availableDriversProvider(widget.detail.booking.id));
        ref.invalidate(pendingDriverOfferProvider(widget.detail.booking.id));
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(availableDriversProvider(widget.detail.booking.id));
    ref.invalidate(pendingDriverOfferProvider(widget.detail.booking.id));
    await Future.wait([
      ref.read(availableDriversProvider(widget.detail.booking.id).future),
      ref.read(pendingDriverOfferProvider(widget.detail.booking.id).future),
    ]);
  }

  Widget _buildDriverChoices(List<AvailableDriver> items) {
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.directions_car_outlined,
        title: 'No drivers available right now',
        message: 'We are checking for online drivers. This list refreshes automatically every few seconds.',
      );
    }
    return Column(
      children: [
        for (final driver in items) ...[
          _DriverChoiceCard(
            driver: driver,
            loading: _selectingDriverId == driver.id,
            disabled: _selectingDriverId != null,
            onChoose: () => _choose(driver),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Future<void> _choose(AvailableDriver driver) async {
    setState(() => _selectingDriverId = driver.id);
    try {
      await ref
          .read(riderRepositoryProvider)
          .selectDriverForBooking(
            bookingId: widget.detail.booking.id,
            driverId: driver.id,
          );
      ref.invalidate(activeBookingProvider);
      ref.invalidate(bookingHistoryProvider);
      ref.invalidate(availableDriversProvider(widget.detail.booking.id));
      ref.invalidate(pendingDriverOfferProvider(widget.detail.booking.id));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Request sent to ${driver.name}. Waiting for the driver to approve or decline.',
            ),
          ),
        );
      }
    } on AppFailure catch (e) {
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(AppFailure.from(e).message)));
      }
    } finally {
      if (mounted) setState(() => _selectingDriverId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final booking = widget.detail.booking;
    final drivers = ref.watch(availableDriversProvider(booking.id));
    final pending = ref.watch(pendingDriverOfferProvider(booking.id));
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          Text('Choose your driver', style: text.headlineLarge),
          const SizedBox(height: 5),
          Text(
            'Your SLIDE is confirmed. Select an available driver below.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 16),
          SlideCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.route, color: AppColors.lime, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(booking.reference, style: text.titleMedium),
                    ),
                    Text(
                      Money.format(booking.fareTotal, booking.currencyCode),
                      style: const TextStyle(
                        color: AppColors.lime,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Pickup: ${booking.pickupAddress ?? 'Selected location'}',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Drop-off: ${booking.dropoffAddress ?? 'Selected location'}',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  '${booking.passengerCount} passenger${booking.passengerCount == 1 ? '' : 's'} · ${Fmt.distanceKm(booking.distanceKm)}',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(child: SectionLabel('Available drivers')),
              IconButton(
                tooltip: 'Refresh drivers',
                onPressed: _refresh,
                icon: const Icon(Icons.refresh, color: AppColors.lime),
              ),
            ],
          ),
          pending.when(
            loading: () => const SizedBox.shrink(),
            error: (_, __) => drivers.when(
              loading: () =>
                  const LoadingView(message: 'Finding nearby drivers…'),
              error: (e, _) => ErrorView(
                message: AppFailure.from(e).message,
                onRetry: _refresh,
              ),
              data: (items) => _buildDriverChoices(items),
            ),
            data: (offer) {
              if (offer == null) {
                return drivers.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: LoadingView(message: 'Finding nearby drivers…'),
                  ),
                  error: (e, _) => ErrorView(
                    message: AppFailure.from(e).message,
                    onRetry: _refresh,
                  ),
                  data: (items) => _buildDriverChoices(items),
                );
              }
              return SlideCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.hourglass_top,
                      color: AppColors.lime,
                      size: 28,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Waiting for ${offer.driverName}',
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${offer.vehicleLabel} · The driver has 60 seconds to approve or decline.',
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'We will refresh this screen automatically if the driver declines or the request expires.',
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Text(
            'Driver availability is checked again when you select. If another passenger books first, you can choose another driver.',
            style: text.bodySmall?.copyWith(color: AppColors.textMuted),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _DriverChoiceCard extends StatelessWidget {
  const _DriverChoiceCard({
    required this.driver,
    required this.loading,
    required this.disabled,
    required this.onChoose,
  });

  final AvailableDriver driver;
  final bool loading;
  final bool disabled;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rating = driver.ratingCount == 0
        ? 'New driver'
        : '${driver.rating.toStringAsFixed(1)} ★ · ${driver.ratingCount} ratings';

    return SlideCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.person,
                  color: AppColors.lime,
                  size: 25,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(driver.name, style: text.titleMedium),
                    const SizedBox(height: 3),
                    Text(rating, style: text.bodySmall),
                  ],
                ),
              ),
              Text(
                '${Fmt.distanceKm(driver.distanceKm)} away · ≈${driver.etaMinutes} min ETA',
                style: text.labelSmall,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.directions_car, color: AppColors.lime),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(driver.vehicleLabel, style: text.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        '${driver.vehicleColour} · ${driver.vehicleRegistration}',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                Text('${driver.vehicleSeats} seats', style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SlideButton(
            label: 'Choose ${driver.name}',
            loading: loading,
            onPressed: disabled ? null : onChoose,
          ),
        ],
      ),
    );
  }
}
