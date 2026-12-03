import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_card.dart';
import '../state/admin_state.dart';

class AdminAuditScreen extends ConsumerWidget {
  const AdminAuditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logs = ref.watch(adminAuditProvider);
    final text = Theme.of(context).textTheme;

    return RefreshIndicator(
      color: AppColors.lime,
      backgroundColor: AppColors.surfaceRaised,
      onRefresh: () async {
        ref.invalidate(adminAuditProvider);
        await ref.read(adminAuditProvider.future);
      },
      child: logs.when(
        loading: () => const LoadingView(message: 'Loading audit trail…'),
        error: (e, _) => ErrorView(
          message: AppFailure.from(e).message,
          onRetry: () => ref.invalidate(adminAuditProvider),
        ),
        data: (rows) {
          if (rows.isEmpty) {
            return const EmptyState(
              icon: Icons.history,
              title: 'No audit records',
              message: 'Administrator actions are recorded here.',
            );
          }
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Audit trail', style: text.headlineMedium),
              const SizedBox(height: 4),
              Text(
                'Append-only, hash-chained record of administrator actions. '
                '${rows.length} recent entries.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 18),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SlideCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                (row['action'] as String?) ?? 'action',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              Fmt.dateTime(
                                DateTime.tryParse(
                                    (row['created_at'] as String?) ?? ''),
                              ),
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${row['actor_email'] ?? 'system'} · '
                          '${row['entity_type'] ?? ''} '
                          '${(row['entity_id'] as String?)?.substring(0, 8) ?? ''}',
                          style: text.bodySmall,
                        ),
                        if (row['row_hash'] != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'hash ${(row['row_hash'] as String).substring(0, 16)}…',
                            style: const TextStyle(
                              fontSize: 9,
                              fontFamily: 'monospace',
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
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
}
