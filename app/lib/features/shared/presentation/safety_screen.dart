import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../rider/state/rider_home_controller.dart';

class SafetyScreen extends ConsumerWidget {
  const SafetyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(platformSettingsProvider).valueOrNull;
    final text = Theme.of(context).textTheme;
    final phone = settings?.emergencyPhone ?? '';
    final label = settings?.emergencyLabel ?? 'SLIDE Safety';

    Future<void> callEmergency() async {
      final uri = Uri(
        scheme: 'tel',
        path: phone.replaceAll(RegExp(r'[^+0-9]'), ''),
      );
      try {
        final launched = await launchUrl(uri);
        if (!launched && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not open the phone dialler.')),
          );
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Could not start the emergency call.')),
          );
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Safety'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.lime,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.black,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  phone.isEmpty ? 'No emergency number configured yet.' : phone,
                  style: TextStyle(
                    color: AppColors.black.withValues(alpha: 0.75),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 14),
                SlideButton(
                  label: phone.isEmpty ? 'Not configured' : 'Call now',
                  icon: Icons.call,
                  variant: SlideButtonVariant.secondary,
                  onPressed: phone.trim().isEmpty ? null : callEmergency,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const SectionLabel('Before you slide'),
          const _Tip(
            icon: Icons.verified_user_outlined,
            title: 'Check the vehicle',
            body:
                'Match the registration, make and colour shown in the app before you get in.',
          ),
          const _Tip(
            icon: Icons.share_location,
            title: 'Share your trip',
            body:
                'Send your trip reference to someone you trust. Live status is visible on the trip screen.',
          ),
          const _Tip(
            icon: Icons.emergency_share_outlined,
            title: 'Use the safety button',
            body:
                'The safety button is on every active trip screen and calls the SLIDE safety line.',
          ),
          const SizedBox(height: 18),
          SlideCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Privacy', style: text.titleMedium),
                const SizedBox(height: 6),
                Text(
                  'Your live location is shared with your driver only while a '
                  'trip is active. Drivers share their location only while '
                  'online. SLIDE does not sell location data.',
                  style: text.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SlideButton(
            label: 'Manage account',
            variant: SlideButtonVariant.secondary,
            onPressed: () => context.push('/account'),
          ),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SlideCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.lime, size: 20),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(body, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
