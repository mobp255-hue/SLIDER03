import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_card.dart';
import '../state/admin_state.dart';

class AdminRidersScreen extends ConsumerStatefulWidget {
  const AdminRidersScreen({super.key});

  @override
  ConsumerState<AdminRidersScreen> createState() => _AdminRidersScreenState();
}

class _AdminRidersScreenState extends ConsumerState<AdminRidersScreen> {
  final _search = TextEditingController();
  String? _query;
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _toggleSuspension(Map<String, dynamic> rider) async {
    final suspended = (rider['is_suspended'] as bool?) ?? false;
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(suspended ? 'Reactivate rider' : 'Suspend rider'),
        content: suspended
            ? const Text('This rider will be able to book again.')
            : TextField(
                controller: controller,
                maxLines: 3,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Reason for suspension',
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext)
                .pop(suspended ? 'reactivate' : controller.text.trim()),
            child: Text(suspended ? 'Reactivate' : 'Suspend'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null) return;
    if (!suspended && reason.isEmpty) return;

    setState(() => _busy = true);
    try {
      await ref.read(adminRepositoryProvider).suspendRider(
            rider['id'] as String,
            !suspended,
            reason: suspended ? null : reason,
          );
      ref.invalidate(adminRidersProvider(_query));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(suspended ? 'Rider reactivated' : 'Rider suspended')),
        );
      }
    } on AppFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final riders = ref.watch(adminRidersProvider(_query));
    final text = Theme.of(context).textTheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    hintText: 'Search riders by name',
                    prefixIcon: Icon(Icons.search, size: 20),
                  ),
                  onSubmitted: (value) => setState(() =>
                      _query = value.trim().isEmpty ? null : value.trim()),
                ),
              ),
              const SizedBox(width: 12),
              IconButton.filled(
                onPressed: () => setState(
                  () => _query =
                      _search.text.trim().isEmpty ? null : _search.text.trim(),
                ),
                icon: const Icon(Icons.search),
              ),
            ],
          ),
        ),
        Expanded(
          child: riders.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              message: AppFailure.from(e).message,
              onRetry: () => ref.invalidate(adminRidersProvider(_query)),
            ),
            data: (rows) {
              if (rows.isEmpty) {
                return const EmptyState(
                  icon: Icons.people_outline,
                  title: 'No riders found',
                  message: 'Registered riders appear here.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final rider = rows[index];
                  final suspended = (rider['is_suspended'] as bool?) ?? false;
                  return SlideCard(
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: AppColors.surfaceHigh,
                          child: Text(
                            Fmt.initials(
                                (rider['full_name'] as String?) ?? 'R'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.lime,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (rider['full_name'] as String?) ??
                                    'Unnamed rider',
                                style: text.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${rider['phone'] ?? 'no phone'} · '
                                '${Fmt.date(DateTime.tryParse((rider['created_at'] as String?) ?? ''))}',
                                style: text.bodySmall,
                              ),
                              if (suspended)
                                const Text(
                                  'Suspended',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.danger,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed:
                              _busy ? null : () => _toggleSuspension(rider),
                          style: TextButton.styleFrom(
                            foregroundColor:
                                suspended ? AppColors.lime : AppColors.danger,
                          ),
                          child: Text(suspended ? 'Reactivate' : 'Suspend'),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
