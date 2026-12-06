import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/driver.dart';
import '../../../core/models/enums.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/status_pill.dart';
import '../state/admin_state.dart';

class AdminDriversScreen extends ConsumerStatefulWidget {
  const AdminDriversScreen({super.key});

  @override
  ConsumerState<AdminDriversScreen> createState() => _AdminDriversScreenState();
}

class _AdminDriversScreenState extends ConsumerState<AdminDriversScreen> {
  final _search = TextEditingController();
  String? _status = 'pending';
  DriverFilter _filter = const DriverFilter(status: 'pending');

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _apply() {
    setState(() {
      _filter = DriverFilter(
        status: _status,
        search: _search.text.trim().isEmpty ? null : _search.text.trim(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final drivers = ref.watch(adminDriversProvider(_filter));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        hintText: 'Search drivers by name',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _search.clear();
                            _apply();
                          },
                        ),
                      ),
                      onSubmitted: (_) => _apply(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton.filled(
                    onPressed: _apply,
                    icon: const Icon(Icons.search),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final entry in const [
                    ('pending', 'Pending'),
                    ('approved', 'Approved'),
                    ('rejected', 'Rejected'),
                    ('suspended', 'Suspended'),
                    (null, 'All'),
                  ])
                    ChoiceChip(
                      label: Text(entry.$2),
                      selected: _status == entry.$1,
                      onSelected: (_) {
                        _status = entry.$1;
                        _apply();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: drivers.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              message: AppFailure.from(e).message,
              onRetry: () => ref.invalidate(adminDriversProvider(_filter)),
            ),
            data: (rows) {
              if (rows.isEmpty) {
                return const EmptyState(
                  icon: Icons.badge_outlined,
                  title: 'No drivers in this view',
                  message: 'Applications will appear here for verification.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _DriverRow(
                  data: rows[index],
                  onTap: () => _openDriver(rows[index]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openDriver(Map<String, dynamic> driver) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _DriverDetailDialog(driver: driver),
    );
    ref.invalidate(adminDriversProvider(_filter));
    ref.invalidate(adminOverviewProvider);
  }
}

class _DriverRow extends StatelessWidget {
  const _DriverRow({required this.data, required this.onTap});

  final Map<String, dynamic> data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = DriverStatus.fromWire(data['status'] as String?);
    final rating = (data['rating_avg'] as num?) ?? 5;
    return Material(
      color: AppColors.surfaceRaised,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.surfaceHigh,
                child: Text(
                  Fmt.initials((data['full_name'] as String?) ?? 'D'),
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
                      (data['full_name'] as String?) ?? 'Unnamed driver',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${data['phone'] ?? 'no phone'} · ★ ${rating.toStringAsFixed(1)} · '
                      '${data['completed_trips'] ?? 0} trips',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              StatusPill.driver(status),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _DriverDetailDialog extends ConsumerStatefulWidget {
  const _DriverDetailDialog({required this.driver});

  final Map<String, dynamic> driver;

  @override
  ConsumerState<_DriverDetailDialog> createState() =>
      _DriverDetailDialogState();
}

class _DriverDetailDialogState extends ConsumerState<_DriverDetailDialog> {
  bool _busy = false;
  String? _error;

  String get driverId => widget.driver['id'] as String;
  DriverStatus get status =>
      DriverStatus.fromWire(widget.driver['status'] as String?);

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(adminDriverDocumentsProvider(driverId));
      ref.invalidate(adminDriverVehiclesProvider(driverId));
      ref.invalidate(adminDriversProvider(const DriverFilter()));
      for (final status in ['pending', 'approved', 'rejected', 'suspended']) {
        ref.invalidate(adminDriversProvider(DriverFilter(status: status)));
      }
      ref.invalidate(adminOverviewProvider);
    } on AppFailure catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeStatus(DriverStatus target, {String? reason}) async {
    await _run(() => ref
        .read(adminRepositoryProvider)
        .setDriverStatus(driverId, target, reason: reason));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Driver set to ${target.label.toLowerCase()}')),
      );
    }
  }

  Future<void> _reasonDialog({
    required String title,
    required String hint,
    required Future<void> Function(String reason) onConfirm,
  }) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.isEmpty) return;
    await onConfirm(reason);
  }

  @override
  Widget build(BuildContext context) {
    final docs = ref.watch(adminDriverDocumentsProvider(driverId));
    final vehicles = ref.watch(adminDriverVehiclesProvider(driverId));
    final earnings = ref.watch(adminDriverEarningsProvider(driverId));
    final text = Theme.of(context).textTheme;
    final rating = (widget.driver['rating_avg'] as num?) ?? 5;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (widget.driver['full_name'] as String?) ?? 'Driver',
                          style: text.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.driver['phone'] ?? 'no phone'} · ★ ${rating.toStringAsFixed(1)} · '
                          '${widget.driver['completed_trips'] ?? 0} completed trips',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  StatusPill.driver(status),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Divider(height: 26),
              if (_error != null) ...[
                InlineError(_error!),
                const SizedBox(height: 12),
              ],
              Expanded(
                child: ListView(
                  children: [
                    const SectionLabel('Documents'),
                    docs.when(
                      loading: () =>
                          const LinearProgressIndicator(minHeight: 2),
                      error: (e, _) => Text(AppFailure.from(e).message),
                      data: (list) {
                        if (list.isEmpty) {
                          return const Text('No documents uploaded yet.');
                        }
                        return Column(
                          children: [
                            for (final doc in list)
                              _DocumentReviewRow(
                                document: doc,
                                busy: _busy,
                                onApprove: () => _run(() => ref
                                    .read(adminRepositoryProvider)
                                    .reviewDocument(doc.id, approve: true)),
                                onReject: () => _reasonDialog(
                                  title: 'Reject ${doc.docType.label}',
                                  hint: 'Why is this document rejected?',
                                  onConfirm: (reason) => _run(() => ref
                                      .read(adminRepositoryProvider)
                                      .reviewDocument(doc.id,
                                          approve: false, reason: reason)),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    const SectionLabel('Vehicles'),
                    vehicles.when(
                      loading: () =>
                          const LinearProgressIndicator(minHeight: 2),
                      error: (e, _) => Text(AppFailure.from(e).message),
                      data: (list) {
                        if (list.isEmpty) {
                          return const Text('No vehicle on file.');
                        }
                        return Column(
                          children: [
                            for (final vehicle in list)
                              SlideCard(
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(vehicle.label,
                                              style: text.titleMedium),
                                          Text(
                                            '${vehicle.colour} · ${vehicle.registration} · '
                                            '${vehicle.seats} seats',
                                            style: text.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Switch(
                                      value: vehicle.isVerified,
                                      onChanged: _busy
                                          ? null
                                          : (value) => _run(() => ref
                                              .read(adminRepositoryProvider)
                                              .verifyVehicle(
                                                  vehicle.id, value)),
                                    ),
                                    Text(
                                      vehicle.isVerified
                                          ? 'Verified'
                                          : 'Unverified',
                                      style: text.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    const SectionLabel('Earnings'),
                    earnings.when(
                      loading: () => const SizedBox.shrink(),
                      error: (e, _) => const SizedBox.shrink(),
                      data: (list) {
                        final total =
                            list.fold<num>(0, (sum, e) => sum + e.netAmount);
                        final currency =
                            list.isEmpty ? 'ZAR' : list.first.currencyCode;
                        return SlideCard(
                          child: Row(
                            children: [
                              Text('Net paid to driver',
                                  style: text.bodyMedium),
                              const Spacer(),
                              Text(
                                Money.format(total, currency),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.lime,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const Divider(height: 26),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (status != DriverStatus.approved)
                    SlideButton(
                      label: 'Approve driver',
                      expand: false,
                      loading: _busy,
                      onPressed: () => _changeStatus(DriverStatus.approved),
                    ),
                  if (status == DriverStatus.pending)
                    SlideButton(
                      label: 'Reject application',
                      expand: false,
                      variant: SlideButtonVariant.secondary,
                      onPressed: () => _reasonDialog(
                        title: 'Reject application',
                        hint: 'Reason shown to the driver',
                        onConfirm: (reason) => _changeStatus(
                            DriverStatus.rejected,
                            reason: reason),
                      ),
                    ),
                  if (status == DriverStatus.approved)
                    SlideButton(
                      label: 'Suspend',
                      expand: false,
                      variant: SlideButtonVariant.secondary,
                      onPressed: () => _reasonDialog(
                        title: 'Suspend driver',
                        hint: 'Reason for suspension',
                        onConfirm: (reason) => _changeStatus(
                            DriverStatus.suspended,
                            reason: reason),
                      ),
                    ),
                  if (status == DriverStatus.suspended ||
                      status == DriverStatus.rejected)
                    SlideButton(
                      label: 'Reactivate / approve',
                      expand: false,
                      variant: SlideButtonVariant.secondary,
                      onPressed: () => _changeStatus(DriverStatus.approved),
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

class _DocumentReviewRow extends ConsumerWidget {
  const _DocumentReviewRow({
    required this.document,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final DriverDocument document;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  Future<void> _view(BuildContext context, WidgetRef ref) async {
    final url = await ref
        .read(adminRepositoryProvider)
        .signedDocumentUrl(document.storagePath);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700, maxHeight: 700),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(document.docType.label)),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Expanded(
                  child: url == null
                      ? const Center(
                          child: Text('Could not create a signed link.'))
                      : Image.network(
                          url,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Center(
                            child: Text(
                              'Preview unavailable. File: ${document.storagePath}',
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        document.status == DocumentStatus.approved
            ? Icons.verified
            : Icons.description_outlined,
        color: document.status == DocumentStatus.approved
            ? AppColors.success
            : AppColors.textSecondary,
      ),
      title: Text(document.docType.label, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
        document.rejectionReason ?? document.status.label,
        style: const TextStyle(fontSize: 11),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
              onPressed: () => _view(context, ref), child: const Text('View')),
          if (document.status != DocumentStatus.approved)
            TextButton(
              onPressed: busy ? null : onApprove,
              child: const Text('Approve'),
            ),
          if (document.status != DocumentStatus.rejected)
            TextButton(
              onPressed: busy ? null : onReject,
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              child: const Text('Reject'),
            ),
        ],
      ),
    );
  }
}
