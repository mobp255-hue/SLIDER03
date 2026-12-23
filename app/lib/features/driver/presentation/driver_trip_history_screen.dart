import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/enums.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/status_pill.dart';
import '../state/driver_state.dart';

class DriverTripHistoryScreen extends ConsumerWidget {
  const DriverTripHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(driverTripHistoryProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(driverTripHistoryProvider);
        await ref.read(driverTripHistoryProvider.future);
      },
      child: history.when(
        loading: () => const LoadingView(message: 'Loading trip history…'),
        error: (e, _) => ErrorView(
          message: AppFailure.from(e).message,
          onRetry: () => ref.invalidate(driverTripHistoryProvider),
        ),
        data: (trips) {
          if (trips.isEmpty) {
            return ListView(
              children: const [
                SizedBox(height: 120),
                EmptyState(
                  icon: Icons.history,
                  title: 'No trip history yet',
                  message:
                      'Trips you accept will appear here with passenger, route and fare details.',
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              Text('Trip history', style: text.headlineLarge),
              const SizedBox(height: 4),
              Text('${trips.length} recent trips', style: text.bodySmall),
              const SizedBox(height: 18),
              for (final detail in trips) ...[
                _DriverHistoryTile(detail: detail),
                const SizedBox(height: 10),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _DriverHistoryTile extends StatelessWidget {
  const _DriverHistoryTile({required this.detail});

  final BookingDetail detail;

  @override
  Widget build(BuildContext context) {
    final booking = detail.booking;
    final text = Theme.of(context).textTheme;
    final completed = booking.status == BookingStatus.completed;

    return Material(
      color: AppColors.surfaceRaised,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.push('/driver/trip/${booking.id}'),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: completed
                      ? AppColors.lime.withValues(alpha: 0.14)
                      : AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  completed ? Icons.check : Icons.history,
                  color: completed ? AppColors.lime : AppColors.textMuted,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.riderName ?? 'Passenger',
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${booking.pickupAddress ?? 'Pickup'} → ${booking.dropoffAddress ?? 'Drop-off'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${Fmt.dateTime(booking.requestedAt)} · ${booking.reference}',
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    StatusPill.booking(booking.status),
                    if (booking.luggageRequired) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Luggage: ${booking.luggagePieces} piece(s) · ${booking.luggageWeightKg?.toStringAsFixed(1) ?? '—'} kg total',
                        style: text.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Money.format(booking.fareTotal, booking.currencyCode),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: AppColors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    Fmt.distanceKm(booking.distanceKm),
                    style: text.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
