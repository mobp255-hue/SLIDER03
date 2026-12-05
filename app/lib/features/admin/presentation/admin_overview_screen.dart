import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_card.dart';
import '../state/admin_state.dart';

class AdminOverviewScreen extends ConsumerWidget {
  const AdminOverviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(adminOverviewProvider);
    final audit = ref.watch(adminAuditProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(adminOverviewProvider);
        ref.invalidate(adminAuditProvider);
        await ref.read(adminOverviewProvider.future);
      },
      child: overview.when(
        loading: () => const LoadingView(message: 'Loading operations…'),
        error: (e, _) => ErrorView(
          message: AppFailure.from(e).message,
          onRetry: () => ref.invalidate(adminOverviewProvider),
        ),
        data: (data) {
          int n(String key) => (data[key] as num?)?.toInt() ?? 0;
          num money(String key) => (data[key] as num?) ?? 0;

          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Operations overview', style: text.headlineMedium),
              const SizedBox(height: 4),
              Text(
                'Live snapshot of the SLIDE platform.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _Stat(
                    label: 'Total riders',
                    value: '${n('total_riders')}',
                    icon: Icons.people_outline,
                  ),
                  _Stat(
                    label: 'Approved drivers',
                    value: '${n('approved_drivers')}',
                    sub: '${n('registered_drivers')} registered',
                    icon: Icons.verified_user_outlined,
                    tone: AppColors.lime,
                  ),
                  _Stat(
                    label: 'Pending verification',
                    value: '${n('pending_drivers')}',
                    icon: Icons.hourglass_top,
                    tone: AppColors.warning,
                  ),
                  _Stat(
                    label: 'Drivers online',
                    value: '${n('online_drivers')}',
                    icon: Icons.sensors,
                    tone: AppColors.success,
                  ),
                  _Stat(
                    label: 'Active bookings',
                    value: '${n('active_bookings')}',
                    icon: Icons.route,
                    tone: AppColors.info,
                  ),
                  _Stat(
                    label: 'Completed trips',
                    value: '${n('completed_bookings')}',
                    icon: Icons.flag_outlined,
                  ),
                  _Stat(
                    label: 'Cancelled',
                    value: '${n('cancelled_bookings')}',
                    icon: Icons.cancel_outlined,
                  ),
                  _Stat(
                    label: 'Failed dispatches',
                    value: '${n('failed_dispatches')}',
                    icon: Icons.error_outline,
                    tone: AppColors.danger,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: SlideCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('GROSS REVENUE', style: text.labelSmall),
                          const SizedBox(height: 6),
                          Text(
                            Money.format(money('completed_revenue_zar'), 'ZAR'),
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: AppColors.lime,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Completed trips, all time',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SlideCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('DRIVER NET EARNINGS', style: text.labelSmall),
                          const SizedBox(height: 6),
                          Text(
                            Money.format(money('driver_net_zar'), 'ZAR'),
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: AppColors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'After commission, all time',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionLabel('Recent administrator activity'),
              audit.when(
                loading: () =>
                    const LoadingView(message: 'Loading audit trail…'),
                error: (e, _) =>
                    Text('Audit unavailable: ${AppFailure.from(e).message}'),
                data: (rows) {
                  if (rows.isEmpty) {
                    return Text('No administrator actions recorded yet.',
                        style: text.bodySmall);
                  }
                  return SlideCard(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Column(
                      children: [
                        for (final row in rows.take(8))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.history,
                                size: 18, color: AppColors.textMuted),
                            title: Text(
                              (row['action'] as String?) ?? 'action',
                              style: const TextStyle(fontSize: 13),
                            ),
                            subtitle: Text(
                              '${row['actor_email'] ?? 'system'} · ${row['entity_type'] ?? ''}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            trailing: Text(
                              Fmt.relative(
                                DateTime.tryParse(
                                    (row['created_at'] as String?) ?? ''),
                              ),
                              style: text.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    required this.icon,
    this.sub,
    this.tone,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? sub;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 210,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tone ?? AppColors.textSecondary),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(sub!,
                style: const TextStyle(
                    fontSize: 10, color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}
