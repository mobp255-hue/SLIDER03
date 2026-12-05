import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_text_field.dart';
import '../state/auth_state.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).resetPassword(_email.text);
      if (mounted) setState(() => _sent = true);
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
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/login'),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: _sent
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.outgoing_mail,
                            size: 52, color: AppColors.lime),
                        const SizedBox(height: 20),
                        Text('Reset link sent', style: text.headlineMedium),
                        const SizedBox(height: 10),
                        Text(
                          'If an account exists for ${_email.text.trim()}, a '
                          'password reset link is on its way.',
                          textAlign: TextAlign.center,
                          style: text.bodyMedium,
                        ),
                        const SizedBox(height: 24),
                        SlideButton(
                          label: 'Back to sign in',
                          onPressed: () => context.go('/login'),
                        ),
                      ],
                    )
                  : Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Reset your password',
                              style: text.headlineLarge),
                          const SizedBox(height: 8),
                          Text(
                            'Enter the email on your SLIDER account and we will '
                            'send you a secure reset link.',
                            style: text.bodyMedium,
                          ),
                          const SizedBox(height: 26),
                          if (_error != null) ...[
                            InlineError(_error!),
                            const SizedBox(height: 16),
                          ],
                          SlideTextField(
                            label: 'Email',
                            controller: _email,
                            hint: 'you@example.com',
                            icon: Icons.alternate_email,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.done,
                            validator: Validators.email,
                          ),
                          const SizedBox(height: 22),
                          SlideButton(
                            label: 'Send reset link',
                            loading: _busy,
                            onPressed: _submit,
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
