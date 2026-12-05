import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/slide_text_field.dart';
import '../state/auth_state.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key, this.embedded = false});

  final bool embedded;

  Future<void> _editProfile(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null) return;
    final name = TextEditingController(text: session.profile.fullName);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          left: 22,
          right: 22,
          top: 22,
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit profile',
                style: Theme.of(sheetContext).textTheme.titleLarge),
            const SizedBox(height: 20),
            SlideTextField(label: 'Full name', controller: name),
            const SizedBox(height: 16),
            const SizedBox(height: 22),
            SlideButton(
              label: 'Save changes',
              onPressed: () async {
                try {
                  await ref.read(authRepositoryProvider).updateProfile(
                        fullName: name.text,
                      );
                  ref.invalidate(sessionProvider);
                  if (sheetContext.mounted) {
                    Navigator.of(sheetContext).pop(true);
                  }
                } on AppFailure catch (e) {
                  if (sheetContext.mounted) {
                    ScaffoldMessenger.of(sheetContext)
                        .showSnackBar(SnackBar(content: Text(e.message)));
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
    name.dispose();
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated')));
    }
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'Your profile will be closed immediately and you will be signed out. '
          'Completed trip and payment records are retained for financial and '
          'legal obligations. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep account'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(authRepositoryProvider).requestAccountDeletion();
      ref.invalidate(sessionProvider);
      if (context.mounted) context.go('/welcome');
    } on AppFailure catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final text = Theme.of(context).textTheme;

    final body = session.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(message: AppFailure.from(e).message),
      data: (info) {
        if (info == null) {
          return const EmptyState(
            icon: Icons.lock_outline,
            title: 'Signed out',
            message: 'Sign in to manage your account.',
          );
        }
        final profile = info.profile;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: AppColors.lime,
                  child: Text(
                    Fmt.initials(profile.displayName),
                    style: const TextStyle(
                      color: AppColors.black,
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(profile.displayName, style: text.titleLarge),
                      const SizedBox(height: 3),
                      Text(profile.email ?? info.user.email ?? '',
                          style: text.bodySmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final role in info.roles) _RoleChip(role: role),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            SlideCard(
              onTap: () => _editProfile(context, ref),
              child: const Row(
                children: [
                  Icon(Icons.edit_outlined, color: AppColors.lime),
                  SizedBox(width: 14),
                  Expanded(child: Text('Edit profile')),
                  Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _PhoneVerificationCard(
              initialPhone: info.user.phone ??
                  profile.phone ??
                  (info.user.userMetadata?['phone'] as String?),
              isVerified:
                  info.user.phone != null && info.user.phoneConfirmedAt != null,
            ),
            const SizedBox(height: 12),
            SlideCard(
              onTap: () => context.push('/notifications'),
              child: const Row(
                children: [
                  Icon(Icons.notifications_none, color: AppColors.lime),
                  SizedBox(width: 14),
                  Expanded(child: Text('Notifications')),
                  Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
            ),
            if (!info.isDriver) ...[
              const SizedBox(height: 12),
              SlideCard(
                onTap: () => context.push('/driver/onboarding'),
                child: const Row(
                  children: [
                    Icon(Icons.directions_car_outlined, color: AppColors.lime),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Drive with SLIDE'),
                          SizedBox(height: 2),
                          Text(
                            'Upload your documents and start earning.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: AppColors.textMuted),
                  ],
                ),
              ),
            ],
            if (info.isAdmin) ...[
              const SizedBox(height: 12),
              SlideCard(
                onTap: () => context.push('/admin'),
                child: const Row(
                  children: [
                    Icon(Icons.shield_outlined, color: AppColors.lime),
                    SizedBox(width: 14),
                    Expanded(child: Text('Admin console')),
                    Icon(Icons.chevron_right, color: AppColors.textMuted),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            const SectionLabel('Account'),
            SlideCard(
              onTap: () => context.push('/safety'),
              child: const Row(
                children: [
                  Icon(Icons.health_and_safety_outlined, color: AppColors.lime),
                  SizedBox(width: 14),
                  Expanded(child: Text('Safety & emergency contacts')),
                  Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SlideButton(
              label: 'Sign out',
              variant: SlideButtonVariant.secondary,
              icon: Icons.logout,
              onPressed: () async {
                await ref.read(authRepositoryProvider).signOut();
                ref.invalidate(sessionProvider);
                if (context.mounted) context.go('/welcome');
              },
            ),
            const SizedBox(height: 12),
            SlideButton(
              label: 'Delete account',
              variant: SlideButtonVariant.ghost,
              onPressed: () => _deleteAccount(context, ref),
            ),
            const SizedBox(height: 18),
            Center(
              child: Text(
                'SLIDE · Beitbridge · v1.0.0',
                style: text.bodySmall,
              ),
            ),
          ],
        );
      },
    );

    if (embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Account'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
        ),
      ),
      body: body,
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    final label = switch (role) {
      'super_admin' => 'Super admin',
      'admin' => 'Admin',
      'driver' => 'Driver',
      'rider' => 'Rider',
      _ => role,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}

class _PhoneVerificationCard extends ConsumerStatefulWidget {
  const _PhoneVerificationCard({
    required this.initialPhone,
    required this.isVerified,
  });

  final String? initialPhone;
  final bool isVerified;

  @override
  ConsumerState<_PhoneVerificationCard> createState() =>
      _PhoneVerificationCardState();
}

class _PhoneVerificationCardState
    extends ConsumerState<_PhoneVerificationCard> {
  late final TextEditingController _phone;
  final _code = TextEditingController();
  String? _pendingPhone;
  String? _error;
  bool _busy = false;
  bool _codeSent = false;
  late bool _verified;

  @override
  void initState() {
    super.initState();
    _phone = TextEditingController(text: widget.initialPhone ?? '');
    _verified = widget.isVerified;
  }

  @override
  void didUpdateWidget(covariant _PhoneVerificationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isVerified) _verified = true;
    if (oldWidget.initialPhone != widget.initialPhone &&
        !_codeSent &&
        widget.initialPhone != null) {
      _phone.text = widget.initialPhone!;
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final normalized = await ref
          .read(authRepositoryProvider)
          .requestPhoneVerification(_phone.text);
      if (!mounted) return;
      setState(() {
        _pendingPhone = normalized;
        _phone.text = normalized;
        _codeSent = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Verification code sent to $normalized')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyCode() async {
    if (_busy || _pendingPhone == null) return;
    if (!RegExp(r'^[0-9]{6}$').hasMatch(_code.text.trim())) {
      setState(() => _error = 'Enter the 6-digit code from your SMS.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).verifyPhoneChange(
            phone: _pendingPhone!,
            token: _code.text,
          );
      if (!mounted) return;
      setState(() {
        _verified = true;
        _codeSent = false;
        _code.clear();
        _pendingPhone = null;
      });
      ref.invalidate(sessionProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Phone number verified successfully.')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.phone_android, color: AppColors.lime),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Phone verification',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(
                  _verified ? Icons.verified : Icons.info_outline,
                  color: _verified ? AppColors.lime : AppColors.textMuted,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _verified
                  ? 'Your phone number is verified.'
                  : 'Verify your phone to help protect your SLIDER account.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _phone,
              enabled: !_codeSent && !_busy,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Mobile number',
                hintText: '+263771234567',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            if (_codeSent) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _code,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: '6-digit verification code',
                  counterText: '',
                  prefixIcon: Icon(Icons.password),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              InlineError(_error!),
            ],
            const SizedBox(height: 14),
            if (_codeSent)
              SlideButton(
                label: 'Verify phone number',
                loading: _busy,
                onPressed: _verifyCode,
              )
            else
              SlideButton(
                label: _verified
                    ? 'Change phone number'
                    : 'Send verification code',
                loading: _busy,
                onPressed: _sendCode,
              ),
          ],
        ),
      ),
    );
  }
}
