import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/enums.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/status_pill.dart';
import '../../auth/state/auth_state.dart';
import '../state/driver_state.dart';

class DriverProfileScreen extends ConsumerWidget {
  const DriverProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final driver = ref.watch(myDriverProvider).valueOrNull;
    final vehicle = ref.watch(primaryVehicleProvider);
    final documents =
        ref.watch(driverDocumentsProvider).valueOrNull ?? const [];
    final text = Theme.of(context).textTheme;

    if (driver == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: AppColors.lime,
              child: Text(
                Fmt.initials(driver.displayName),
                style: const TextStyle(
                  color: AppColors.black,
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(driver.displayName, style: text.titleLarge),
                  const SizedBox(height: 4),
                  StatusPill.driver(driver.status),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _Stat(
                label: 'Rating',
                value: driver.ratingAvg.toStringAsFixed(1),
                icon: Icons.star_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stat(
                label: 'Trips',
                value: '${driver.completedTrips}',
                icon: Icons.route_outlined,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stat(
                label: 'Status',
                value: driver.isOnline ? 'Online' : 'Offline',
                icon: Icons.circle,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const SectionLabel('Vehicle'),
        SlideCard(
          child: vehicle == null
              ? const Text('No vehicle on file.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(vehicle.label, style: text.titleMedium),
                        ),
                        StatusPill(
                          label: vehicle.isVerified ? 'Verified' : 'Pending',
                          tone: vehicle.isVerified
                              ? StatusTone.positive
                              : StatusTone.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${vehicle.colour} · ${vehicle.registration} · ${vehicle.seats} seats',
                      style: text.bodySmall,
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 20),
        const SectionLabel('Documents'),
        SlideCard(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: documents.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No documents uploaded.'),
                )
              : Column(
                  children: [
                    for (final doc in documents)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          doc.status == DocumentStatus.approved
                              ? Icons.verified
                              : Icons.description_outlined,
                          size: 20,
                          color: doc.status == DocumentStatus.approved
                              ? AppColors.success
                              : AppColors.textMuted,
                        ),
                        title: Text(
                          doc.docType.label,
                          style: const TextStyle(fontSize: 13),
                        ),
                        trailing: StatusPill(
                          label: doc.status.label,
                          tone: switch (doc.status) {
                            DocumentStatus.approved => StatusTone.positive,
                            DocumentStatus.rejected => StatusTone.danger,
                            DocumentStatus.pending => StatusTone.warning,
                          },
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 20),
        SlideCard(
          onTap: () => context.push('/account'),
          child: const Row(
            children: [
              Icon(Icons.manage_accounts_outlined, color: AppColors.lime),
              SizedBox(width: 14),
              Expanded(child: Text('Account settings')),
              Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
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
        const SizedBox(height: 20),
        SlideButton(
          label: 'Sign out',
          variant: SlideButtonVariant.secondary,
          icon: Icons.logout,
          onPressed: () async {
            ref.read(driverLocationPumpProvider).stop();
            await ref.read(authRepositoryProvider).signOut();
            ref.invalidate(sessionProvider);
            if (context.mounted) context.go('/welcome');
          },
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: AppColors.lime),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}
