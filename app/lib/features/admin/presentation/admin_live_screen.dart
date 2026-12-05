import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/slide_map.dart';
import '../state/admin_state.dart';

class AdminLiveScreen extends ConsumerWidget {
  const AdminLiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(adminLiveFeedProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(adminLiveFeedProvider);
        await ref.read(adminLiveFeedProvider.future);
      },
      child: feed.when(
        loading: () => const LoadingView(message: 'Loading live operations…'),
        error: (e, _) => ErrorView(
          message: AppFailure.from(e).message,
          onRetry: () => ref.invalidate(adminLiveFeedProvider),
        ),
        data: (data) {
          final drivers =
              data.drivers.where((d) => (d['lat'] as num?) != null).toList();
          final markers = [
            for (final driver in drivers)
              MapMarkerSpec(
                point: LatLng(
                  (driver['lat'] as num).toDouble(),
                  (driver['lng'] as num).toDouble(),
                ),
                child: const DriverPin(),
                width: 34,
                height: 34,
              ),
          ];
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Live operations', style: text.headlineMedium),
              const SizedBox(height: 4),
              Text(
                '${drivers.length} drivers reporting · '
                '${data.activeBookings.length} active trips · '
                '${data.failedBookings.length} failed dispatches',
                style: text.bodySmall,
              ),
              const SizedBox(height: 16),
              SlideMap(
                centre: drivers.isEmpty
                    ? const LatLng(-22.2167, 30.0)
                    : LatLng(
                        (drivers.first['lat'] as num).toDouble(),
                        (drivers.first['lng'] as num).toDouble(),
                      ),
                zoom: 12.5,
                height: 320,
                markers: markers,
              ),
              const SizedBox(height: 22),
              const SectionLabel('Active bookings'),
              if (data.activeBookings.isEmpty)
                Text('No active bookings right now.', style: text.bodySmall)
              else
                for (final booking in data.activeBookings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _BookingRow(booking: booking),
                  ),
              const SizedBox(height: 22),
              const SectionLabel('Failed dispatches'),
              if (data.failedBookings.isEmpty)
                Text('No failed dispatches.', style: text.bodySmall)
              else
                for (final booking in data.failedBookings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _BookingRow(
                      booking: booking,
                      canAssign: true,
                      onAssign: () => _assign(context, ref, booking, drivers),
                    ),
                  ),
              const SizedBox(height: 22),
              const SectionLabel('Drivers online'),
              for (final driver in data.drivers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SlideCard(
                    child: Row(
                      children: [
                        const Icon(Icons.sensors,
                            size: 16, color: AppColors.lime),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${driver['full_name'] ?? 'Driver'} · '
                            '${driver['make'] ?? ''} ${driver['model'] ?? ''} · '
                            '${driver['registration'] ?? ''}',
                            style: text.bodyMedium,
                          ),
                        ),
                        Text(
                          '★ ${((driver['rating_avg'] as num?) ?? 5).toStringAsFixed(1)}',
                          style: text.bodySmall,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          driver['is_available'] == true
                              ? 'Available'
                              : 'On trip',
                          style: TextStyle(
                            fontSize: 11,
                            color: driver['is_available'] == true
                                ? AppColors.success
                                : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _assign(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
    List<Map<String, dynamic>> drivers,
  ) async {
    if (drivers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No online drivers to assign.')),
      );
      return;
    }
    final driverId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Assign a driver'),
        children: [
          for (final driver in drivers)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(driver['id'] as String),
              child: Text(
                '${driver['full_name'] ?? 'Driver'} · '
                '${driver['registration'] ?? ''} '
                '${driver['is_available'] == true ? '(available)' : '(on trip)'}',
              ),
            ),
        ],
      ),
    );
    if (driverId == null) return;
    try {
      await ref
          .read(adminRepositoryProvider)
          .assignDriver(booking['id'] as String, driverId);
      ref.invalidate(adminLiveFeedProvider);
      ref.invalidate(adminOverviewProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Driver assigned')),
        );
      }
    } on AppFailure catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}

class _BookingRow extends StatelessWidget {
  const _BookingRow({
    required this.booking,
    this.canAssign = false,
    this.onAssign,
  });

  final Map<String, dynamic> booking;
  final bool canAssign;
  final VoidCallback? onAssign;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SlideCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${booking['reference'] ?? ''} · ${booking['status'] ?? ''}',
                  style: text.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  '${booking['pickup_address'] ?? 'Pickup'} → '
                  '${booking['dropoff_address'] ?? 'Drop-off'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall,
                ),
                Text(
                  '${booking['rider_name'] ?? 'Rider'} · '
                  '${booking['driver_name'] ?? 'no driver'} · '
                  '${Fmt.relative(DateTime.tryParse((booking['requested_at'] as String?) ?? ''))}',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          Text(
            Money.format(
              (booking['fare_total'] as num?) ?? 0,
              (booking['currency_code'] as String?) ?? 'ZAR',
            ),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (canAssign) ...[
            const SizedBox(width: 12),
            TextButton(onPressed: onAssign, child: const Text('Assign')),
          ],
        ],
      ),
    );
  }
}
