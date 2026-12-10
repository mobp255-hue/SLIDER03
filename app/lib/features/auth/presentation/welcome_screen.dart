import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_logo.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SlideLogo(size: 44),
                  const SizedBox(width: 12),
                  Text(
                    'SLIDE',
                    style: text.titleLarge?.copyWith(letterSpacing: 3),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.borderStrong),
                      borderRadius: BorderRadius.circular(40),
                    ),
                    child: Text(
                      'BEITBRIDGE',
                      style: text.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Container(
                width: 72,
                height: 6,
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(height: 22),
              Text('Slide\nanywhere.', style: text.displayLarge),
              const SizedBox(height: 14),
              Text(
                'Fixed fares. Verified drivers. No surprises at the end of the '
                'ride. SLIDE gets you across town for a price you see before '
                'you book.',
                style: text.bodyLarge?.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: _Stat(
                      value: 'R13.08+',
                      label: 'CHIPI shared / seat',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Stat(value: 'R25', label: 'SOLO border'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Stat(value: 'R40', label: 'SOLO local'),
                  ),
                ],
              ),
              const Spacer(),
              SlideButton(
                label: 'Create an account',
                icon: Icons.arrow_forward,
                onPressed: () => context.push('/register'),
              ),
              const SizedBox(height: 12),
              SlideButton(
                label: 'I already have an account',
                variant: SlideButtonVariant.secondary,
                onPressed: () => context.push('/login'),
              ),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  'FAIR PRICE. ALWAYS.',
                  style: text.labelSmall?.copyWith(
                    color: AppColors.lime,
                    letterSpacing: 3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.lime,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
