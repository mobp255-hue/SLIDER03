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
import '../state/rider_home_controller.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(bookingHistoryProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(bookingHistoryProvider);
        await ref.read(bookingHistoryProvider.future);
      },
      child: history.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(
          message: AppFailure.from(e).message,
          onRetry: () => ref.invalidate(bookingHistoryProvider),
        ),
        data: (bookings) {
          if (bookings.isEmpty) {
            return ListView(
              children: const [
                SizedBox(height: 120),
                EmptyState(
                  icon: Icons.route_outlined,
                  title: 'No trips yet',
                  message:
                      'Your completed and cancelled SLIDEs will appear here.',
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              Text('Your trips', style: text.headlineLarge),
              const SizedBox(height: 4),
              Text('${bookings.length} recent bookings', style: text.bodySmall),
              const SizedBox(height: 18),
              for (final booking in bookings) ...[
                _HistoryTile(detail: booking),
                const SizedBox(height: 10),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.detail});

  final BookingDetail detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final booking = detail.booking;
    final completed = booking.status == BookingStatus.completed;
    return Material(
      color: AppColors.surfaceRaised,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.push('/rider/trip/${booking.id}'),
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
                  completed ? Icons.check : Icons.close,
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
                      '${booking.pickupAddress ?? 'Pickup'} → '
                      '${booking.dropoffAddress ?? 'Drop-off'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail.driverName == null
                          ? 'Driver not assigned'
                          : '${detail.driverName} · ${detail.vehicleLabel} · ${detail.vehicleRegistration ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: 3),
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
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: completed ? AppColors.white : AppColors.textMuted,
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
