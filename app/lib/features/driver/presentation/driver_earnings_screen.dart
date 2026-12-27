import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/driver.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_card.dart';
import '../state/driver_state.dart';

class DriverEarningsScreen extends ConsumerWidget {
  const DriverEarningsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(driverEarningsSummaryProvider);
    final earnings = ref.watch(driverEarningsProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(driverEarningsProvider);
        await ref.read(driverEarningsProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          Text('Earnings', style: text.headlineLarge),
          const SizedBox(height: 4),
          Text(
            'Your net earnings after any platform commission.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 18),
          // Both supported currencies stay visible as separate totals. Never
          // add USD and ZAR or silently convert completed trip earnings.
          Wrap(
            spacing: 8,
            children: [
              for (final currency in const ['USD', 'ZAR'])
                ChoiceChip(
                  label: Text(currency),
                  selected: summary.currencyCode == currency,
                  onSelected: (selected) {
                    if (selected) {
                      ref.read(driverEarningsCurrencyProvider.notifier).state =
                          currency;
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          SlideCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TOTAL EARNED', style: text.labelSmall),
                const SizedBox(height: 4),
                Text(
                  Money.format(summary.total, summary.currencyCode),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: AppColors.lime,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _Figure(
                        label: 'Today',
                        value: Money.format(
                          summary.today,
                          summary.currencyCode,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _Figure(
                        label: 'This week',
                        value: Money.format(summary.week, summary.currencyCode),
                      ),
                    ),
                    Expanded(
                      child: _Figure(
                        label: 'This month',
                        value: Money.format(
                          summary.month,
                          summary.currencyCode,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceRaised,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.percent, size: 18, color: AppColors.lime),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Launch policy: drivers keep 100% of trip earnings for the '
                    'first six months. Any future commission is capped at 5% '
                    'and never applied to completed trips.',
                    style: text.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const SectionLabel('Transactions'),
          earnings.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: LoadingView(message: 'Loading earnings…'),
            ),
            error: (e, _) => ErrorView(
              message: AppFailure.from(e).message,
              onRetry: () => ref.invalidate(driverEarningsProvider),
            ),
            data: (rows) {
              if (rows.isEmpty) {
                return const EmptyState(
                  icon: Icons.payments_outlined,
                  title: 'No earnings yet',
                  message: 'Complete your first trip to see earnings here.',
                );
              }
              return Column(
                children: [
                  for (final row in rows) ...[
                    _EarningTile(earning: row),
                    const SizedBox(height: 8),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _EarningTile extends StatelessWidget {
  const _EarningTile({required this.earning});

  final DriverEarning earning;

  @override
  Widget build(BuildContext context) {
    final commission = earning.commissionAmount;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.lime.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.south_west,
              size: 18,
              color: AppColors.lime,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Money.format(earning.netAmount, earning.currencyCode),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${Fmt.dateTime(earning.earnedAt)} · ${earning.payoutStatus}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Gross ${Money.format(earning.grossAmount, earning.currencyCode)}',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                commission == 0
                    ? 'No commission'
                    : 'Commission ${Money.format(commission, earning.currencyCode)}',
                style: TextStyle(
                  fontSize: 11,
                  color:
                      commission == 0 ? AppColors.success : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
