import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/misc.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../state/admin_state.dart';
import 'coverage_form.dart';

class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  ConsumerState<AdminSettingsScreen> createState() =>
      _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends ConsumerState<AdminSettingsScreen> {
  final _radius = TextEditingController();
  final _timeout = TextEditingController();
  final _quoteTtl = TextEditingController();
  final _emergencyLabel = TextEditingController();
  final _emergencyPhone = TextEditingController();
  String _dispatchMode = 'auto_nearest';
  bool _initialised = false;
  bool _busy = false;
  String? _error;
  String? _saved;

  @override
  void dispose() {
    _radius.dispose();
    _timeout.dispose();
    _quoteTtl.dispose();
    _emergencyLabel.dispose();
    _emergencyPhone.dispose();
    super.dispose();
  }

  void _hydrate(PlatformSettings settings) {
    if (_initialised) return;
    _initialised = true;
    _dispatchMode = settings.dispatchMode;
    _radius.text = settings.dispatchRadiusKm.toString();
    _timeout.text = settings.acceptTimeoutSeconds.toString();
    _quoteTtl.text = settings.fareQuoteTtlSeconds.toString();
    _emergencyLabel.text = settings.emergencyLabel;
    _emergencyPhone.text = settings.emergencyPhone;
  }

  Future<void> _save(PlatformSettings settings) async {
    setState(() {
      _busy = true;
      _error = null;
      _saved = null;
    });
    try {
      final repo = ref.read(adminRepositoryProvider);
      await repo.updateSetting('dispatch_mode', _dispatchMode);
      await repo.updateSetting(
        'dispatch_radius_km',
        num.tryParse(_radius.text.trim()) ?? settings.dispatchRadiusKm,
      );
      await repo.updateSetting(
        'dispatch_accept_timeout_seconds',
        int.tryParse(_timeout.text.trim()) ?? settings.acceptTimeoutSeconds,
      );
      await repo.updateSetting(
        'fare_quote_ttl_seconds',
        int.tryParse(_quoteTtl.text.trim()) ?? settings.fareQuoteTtlSeconds,
      );
      await repo.updateSetting('emergency_contact', {
        'label': _emergencyLabel.text.trim(),
        'phone': _emergencyPhone.text.trim(),
      });
      ref.invalidate(adminSettingsProvider);
      if (mounted) setState(() => _saved = 'Settings saved');
    } on AppFailure catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(adminSettingsProvider);
    final text = Theme.of(context).textTheme;

    return settings.when(
      loading: () => const LoadingView(message: 'Loading configuration…'),
      error: (e, _) => ErrorView(
        message: AppFailure.from(e).message,
        onRetry: () => ref.invalidate(adminSettingsProvider),
      ),
      data: (value) {
        _hydrate(value);
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('Platform configuration', style: text.headlineMedium),
            const SizedBox(height: 4),
            Text('Changes are audited and apply immediately.',
                style: text.bodySmall),
            const SizedBox(height: 18),
            if (_error != null) ...[
              InlineError(_error!),
              const SizedBox(height: 12),
            ],
            if (_saved != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(_saved!,
                    style: const TextStyle(color: AppColors.success)),
              ),
              const SizedBox(height: 12),
            ],
            const CoverageForm(),
            const SizedBox(height: 16),
            const SectionLabel('Dispatch'),
            SlideCard(
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _dispatchMode,
                    decoration: const InputDecoration(
                        labelText: 'Default dispatch mode'),
                    items: const [
                      DropdownMenuItem(
                        value: 'auto_nearest',
                        child: Text('Automatic nearest driver'),
                      ),
                      DropdownMenuItem(
                        value: 'broadcast',
                        child: Text('Broadcast to eligible drivers'),
                      ),
                    ],
                    onChanged: (v) =>
                        setState(() => _dispatchMode = v ?? _dispatchMode),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _radius,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Dispatch radius (km)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _timeout,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Accept timeout (seconds)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _quoteTtl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Fare quote validity (seconds)',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SectionLabel('Safety'),
            SlideCard(
              child: Column(
                children: [
                  TextField(
                    controller: _emergencyLabel,
                    decoration: const InputDecoration(
                        labelText: 'Emergency contact label'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _emergencyPhone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                        labelText: 'Emergency phone number'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SectionLabel('Payment providers'),
            SlideCard(
              child: Column(
                children: [
                  for (final provider in ['ecocash', 'innbucks', 'card'])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        value.providerEnabled(provider)
                            ? Icons.check_circle
                            : Icons.pause_circle_outline,
                        color: value.providerEnabled(provider)
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                      title: Text(provider.toUpperCase()),
                      subtitle: Text(
                        value.providerDisabledReason(provider) ??
                            (value.providerEnabled(provider)
                                ? 'Enabled'
                                : 'Not configured'),
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Text(
                        value.providerEnabled(provider) ? 'Enabled' : 'Pending',
                        style: TextStyle(
                          fontSize: 11,
                          color: value.providerEnabled(provider)
                              ? AppColors.success
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    'Providers can only be enabled after official API credentials '
                    'and webhook verification are configured. Cash always works.',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SectionLabel('Launch'),
            SlideCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Platform launch date', style: text.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    value.launchDate == null
                        ? 'Not set'
                        : '${value.launchDate!.toLocal()}'.split(' ').first,
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Drivers keep 100% of earnings until six months after this '
                    'date. Commission is capped at '
                    '${value.commissionMaxPercent.toStringAsFixed(0)}%.',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SlideButton(
              label: 'Save settings',
              loading: _busy,
              onPressed: () => _save(value),
            ),
          ],
        );
      },
    );
  }
}
