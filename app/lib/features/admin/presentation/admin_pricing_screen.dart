import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/catalogue.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_card.dart';
import '../state/admin_state.dart';

class AdminPricingScreen extends ConsumerWidget {
  const AdminPricingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(adminServicesProvider);
    final pricing = ref.watch(adminPricingProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(adminServicesProvider);
        ref.invalidate(adminPricingProvider);
      },
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Pricing engine', style: text.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Fares are calculated on the server. Changes apply to future quotes '
            'only; confirmed bookings keep their original fare.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 18),
          services.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              message: AppFailure.from(e).message,
              onRetry: () => ref.invalidate(adminServicesProvider),
            ),
            data: (list) {
              if (list.isEmpty) {
                return const EmptyState(
                  icon: Icons.price_change_outlined,
                  title: 'No services',
                  message: 'Create a service before setting fares.',
                );
              }
              final rules = pricing.valueOrNull ?? const <PricingRule>[];
              return Column(
                children: [
                  for (final service in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _ServicePricingCard(
                        service: service,
                        rule: rules
                            .where((r) => r.serviceId == service.id)
                            .firstOrNull,
                        onEdit: (rule) => _edit(context, ref, service, rule),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          const SectionLabel('Currencies'),
          ref.watch(adminCurrenciesProvider).when(
                loading: () => const SizedBox.shrink(),
                error: (e, _) => Text(AppFailure.from(e).message),
                data: (rows) => SlideCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    children: [
                      for (final row in rows)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${row['code']} · ${row['name']}'),
                          subtitle: Text('Symbol ${row['symbol']}'),
                          trailing: Text(
                            row['is_active'] == true ? 'Active' : 'Inactive',
                            style: TextStyle(
                              fontSize: 11,
                              color: row['is_active'] == true
                                  ? AppColors.success
                                  : AppColors.textMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    SlideService service,
    PricingRule? rule,
  ) async {
    final base = TextEditingController(
      text: (rule?.baseFare ?? 0).toStringAsFixed(2),
    );
    final perKm = TextEditingController(
      text: (rule?.perKmRate ?? 0).toStringAsFixed(2),
    );
    final minimum = TextEditingController(
      text: (rule?.minimumFare ?? 0).toStringAsFixed(2),
    );
    final maxDistance = TextEditingController(
      text: rule?.maximumDistanceKm?.toString() ?? '',
    );
    final notes = TextEditingController(text: rule?.notes ?? '');
    String? error;
    var busy = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          title: Text('Fare · ${service.name}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Currency ${rule?.currencyCode ?? 'ZAR'}. The new rule takes '
                    'effect immediately and expires the previous one.',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: base,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Base fare'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: perKm,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Per km rate'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: minimum,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Minimum fare'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: maxDistance,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Maximum distance (km, optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notes,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    InlineError(error!),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final baseValue = num.tryParse(base.text.trim());
                      final perKmValue = num.tryParse(perKm.text.trim());
                      final minValue = num.tryParse(minimum.text.trim());
                      if (baseValue == null ||
                          perKmValue == null ||
                          minValue == null) {
                        setState(() => error = 'Enter valid amounts.');
                        return;
                      }
                      setState(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await ref
                            .read(adminRepositoryProvider)
                            .upsertPricingRule(
                              serviceId: service.id,
                              baseFare: baseValue,
                              perKmRate: perKmValue,
                              minimumFare: minValue,
                              maximumDistanceKm:
                                  num.tryParse(maxDistance.text.trim()),
                              notes: notes.text.trim().isEmpty
                                  ? null
                                  : notes.text.trim(),
                            );
                        ref.invalidate(adminPricingProvider);
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      } on AppFailure catch (e) {
                        setState(() => error = e.message);
                      } finally {
                        setState(() => busy = false);
                      }
                    },
              child: Text(busy ? 'Saving…' : 'Save fare'),
            ),
          ],
        ),
      ),
    );
    base.dispose();
    perKm.dispose();
    minimum.dispose();
    maxDistance.dispose();
    notes.dispose();
  }
}

class _ServicePricingCard extends StatelessWidget {
  const _ServicePricingCard({
    required this.service,
    required this.rule,
    required this.onEdit,
  });

  final SlideService service;
  final PricingRule? rule;
  final void Function(PricingRule? rule) onEdit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final current = rule;
    return SlideCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(service.name, style: text.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      '${service.code} · ${service.category.label}'
                      '${service.isShared ? ' · shared · max ${service.maxPassengers}' : ''}',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              if (current != null)
                Text(
                  Money.format(current.baseFare, current.currencyCode),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.lime,
                  ),
                ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: () => onEdit(current),
                child: Text(current == null ? 'Set fare' : 'Edit'),
              ),
            ],
          ),
          if (current != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _Chip('Per km',
                    Money.format(current.perKmRate, current.currencyCode)),
                _Chip('Minimum',
                    Money.format(current.minimumFare, current.currencyCode)),
                if (current.maximumDistanceKm != null)
                  _Chip(
                      'Max km', current.maximumDistanceKm!.toStringAsFixed(0)),
                _Chip('Since', Fmt.date(current.effectiveFrom)),
              ],
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('No active pricing rule.', style: text.bodySmall),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label $value',
        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
      ),
    );
  }
}
