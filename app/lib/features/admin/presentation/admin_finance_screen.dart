import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/driver.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/status_pill.dart';
import '../state/admin_state.dart';

class AdminFinanceScreen extends ConsumerWidget {
  const AdminFinanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments = ref.watch(adminPaymentsProvider);
    final earnings = ref.watch(adminEarningsProvider);
    final commission = ref.watch(adminCommissionProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(adminPaymentsProvider);
        ref.invalidate(adminEarningsProvider);
        ref.invalidate(adminCommissionProvider);
      },
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Financial management', style: text.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Cash is recorded by the driver at trip completion. Digital '
            'payments are only marked paid after server-side verification.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _TotalCard(
                  label: 'Collected (recorded)',
                  value: payments.when(
                    loading: () => '…',
                    error: (_, __) => '—',
                    data: (rows) {
                      final paid = rows.where((p) => p.status.wire == 'paid');
                      final total =
                          paid.fold<num>(0, (sum, p) => sum + p.amount);
                      return Money.format(total,
                          paid.isEmpty ? 'ZAR' : paid.first.currencyCode);
                    },
                  ),
                  icon: Icons.payments_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _TotalCard(
                  label: 'Driver net earnings',
                  value: earnings.when(
                    loading: () => '…',
                    error: (_, __) => '—',
                    data: (rows) {
                      final total =
                          rows.fold<num>(0, (sum, e) => sum + e.netAmount);
                      return Money.format(total,
                          rows.isEmpty ? 'ZAR' : rows.first.currencyCode);
                    },
                  ),
                  icon: Icons.account_balance_wallet_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _TotalCard(
                  label: 'Commission',
                  value: earnings.when(
                    loading: () => '…',
                    error: (_, __) => '—',
                    data: (rows) {
                      final total = rows.fold<num>(
                          0, (sum, e) => sum + e.commissionAmount);
                      return Money.format(total,
                          rows.isEmpty ? 'ZAR' : rows.first.currencyCode);
                    },
                  ),
                  icon: Icons.percent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const SectionLabel('Commission policy'),
          commission.when(
            loading: () => const SizedBox.shrink(),
            error: (e, _) => Text(AppFailure.from(e).message),
            data: (rows) {
              if (rows.isEmpty) {
                return const Text('No commission settings configured.');
              }
              return SlideCard(
                child: Column(
                  children: [
                    for (final row in rows)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading:
                            const Icon(Icons.percent, color: AppColors.lime),
                        title: Text('${row['percentage']}% commission'),
                        subtitle: Text(
                          'Effective ${Fmt.date(DateTime.tryParse((row['effective_from'] as String?) ?? ''))}'
                          '${row['driver_full_share_until'] != null ? ' · driver keeps 100% until ${Fmt.date(DateTime.tryParse(row['driver_full_share_until'] as String))}' : ''}',
                        ),
                        trailing: Text(
                          (row['notes'] as String?) ?? '',
                          style: const TextStyle(
                              fontSize: 10, color: AppColors.textMuted),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          const SectionLabel('Payments'),
          payments.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              message: AppFailure.from(e).message,
              onRetry: () => ref.invalidate(adminPaymentsProvider),
            ),
            data: (rows) {
              if (rows.isEmpty) {
                return const EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'No payments yet',
                  message: 'Payments appear when trips complete.',
                );
              }
              return Column(
                children: [
                  for (final payment in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _PaymentRow(payment: payment),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          const SectionLabel('Driver earnings ledger'),
          earnings.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              message: AppFailure.from(e).message,
              onRetry: () => ref.invalidate(adminEarningsProvider),
            ),
            data: (rows) {
              if (rows.isEmpty) {
                return const EmptyState(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'No earnings yet',
                  message: 'The ledger fills as trips complete.',
                );
              }
              return SlideCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(
                  children: [
                    for (final row in rows)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${Money.format(row.netAmount, row.currencyCode)} net',
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          '${Fmt.dateTime(row.earnedAt)} · gross '
                          '${Money.format(row.grossAmount, row.currencyCode)} · '
                          'commission ${Money.format(row.commissionAmount, row.currencyCode)}',
                          style: const TextStyle(fontSize: 10),
                        ),
                        trailing: StatusPill(
                          label: row.payoutStatus,
                          tone: row.payoutStatus == 'paid'
                              ? StatusTone.positive
                              : StatusTone.warning,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.lime),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.payment});

  final Payment payment;

  @override
  Widget build(BuildContext context) {
    return SlideCard(
      child: Row(
        children: [
          Icon(
            payment.method.icon,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${payment.method.label} · ${Money.format(payment.amount, payment.currencyCode)}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${Fmt.dateTime(payment.createdAt)} · ${payment.providerReference ?? payment.id.substring(0, 8)}',
                  style:
                      const TextStyle(fontSize: 10, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          StatusPill.payment(payment.status),
        ],
      ),
    );
  }
}
