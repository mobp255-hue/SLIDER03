import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/booking.dart';
import '../../../core/models/catalogue.dart';
import '../../../core/models/enums.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/failures.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/feedback.dart';
import '../../../core/widgets/money_text.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_card.dart';
import '../../../core/widgets/slide_map.dart';
import '../../auth/state/auth_state.dart';
import '../data/landmarks.dart';
import '../data/saved_places.dart';
import '../state/rider_home_controller.dart';
import 'active_trip_view.dart';
import 'booking_confirm_sheet.dart';

class RiderHomeScreen extends ConsumerStatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  ConsumerState<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends ConsumerState<RiderHomeScreen> {
  bool _appliedDeviceLocation = false;

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(activeBookingProvider);
    final activeBooking = active.valueOrNull;

    // App-restart recovery: an unfinished trip is restored from the server and
    // shown immediately instead of dropping the rider back on the search screen.
    if (activeBooking != null) {
      return ActiveTripView(detail: activeBooking, embedded: true);
    }

    ref.listen<AsyncValue<LocationFix>>(currentLocationProvider, (_, next) {
      final fix = next.valueOrNull;
      if (!_appliedDeviceLocation && fix != null && !fix.isApproximate) {
        _appliedDeviceLocation = true;
        ref.read(riderHomeProvider.notifier).setPickup(fix.point);
      }
    });

    final state = ref.watch(riderHomeProvider);
    final session = ref.watch(sessionProvider).valueOrNull;
    final firstName = (session?.profile.displayName ?? '').split(' ').first;

    return Stack(
      children: [
        Column(
          children: [
            Expanded(
              flex: 5,
              child: Stack(
                children: [
                  SlideMap(
                    centre: state.dropoff ?? state.pickup,
                    zoom: state.dropoff == null ? 14.2 : 13.2,
                    rounded: 0,
                    padding: EdgeInsets.zero,
                    onTap: (point) => ref
                        .read(riderHomeProvider.notifier)
                        .setDropoff(point, label: 'Pin on map'),
                    markers: [
                      MapMarkerSpec(
                        point: state.pickup,
                        child: const PickupPin(),
                        height: 56,
                        width: 60,
                      ),
                      if (state.dropoff != null)
                        MapMarkerSpec(
                          point: state.dropoff!,
                          child: const DropoffPin(),
                          height: 56,
                          width: 60,
                        ),
                    ],
                    route: state.dropoff == null
                        ? const []
                        : [state.pickup, state.dropoff!],
                  ),
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 8,
                    left: 16,
                    right: 16,
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.black.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.location_on,
                                    color: AppColors.lime, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'BEITBRIDGE · ${state.pickupLabel.toUpperCase()}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                      color: AppColors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _RoundButton(
                          icon: Icons.notifications_none,
                          onTap: () => context.push('/notifications'),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: _RoundButton(
                      icon: Icons.my_location,
                      onTap: () async {
                        final fix =
                            await ref.read(locationServiceProvider).current();
                        if (fix.isApproximate) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Location unavailable. Enable GPS permission '
                                  'to centre the map on you.',
                                ),
                              ),
                            );
                          }
                          return;
                        }
                        ref
                            .read(riderHomeProvider.notifier)
                            .setPickup(fix.point);
                      },
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 6,
              child: _BookingPanel(firstName: firstName),
            ),
          ],
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.black.withValues(alpha: 0.85),
      shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Icon(icon, size: 20, color: AppColors.white),
        ),
      ),
    );
  }
}

class _BookingPanel extends ConsumerWidget {
  const _BookingPanel({required this.firstName});

  final String firstName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(riderHomeProvider);
    final services = ref.watch(servicesProvider);
    final saved = ref.watch(savedPlacesProvider).valueOrNull ?? const [];
    final text = Theme.of(context).textTheme;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.black,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        children: [
          Text(
            firstName.isEmpty ? 'Where are you sliding to?' : 'Hi $firstName',
            style: text.bodySmall,
          ),
          Text(
            'Where are you\nsliding to?',
            style: text.displayMedium,
          ),
          const SizedBox(height: 16),
          _LocationFields(state: state),
          const SizedBox(height: 14),
          if (state.dropoff == null)
            _DestinationPicker(saved: saved)
          else ...[
            const SectionLabel('Choose your SLIDE'),
            services.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: LoadingView(message: 'Checking fares…'),
              ),
              error: (e, _) => ErrorView(
                message: AppFailure.from(e).message,
                onRetry: () => ref.invalidate(servicesProvider),
              ),
              data: (list) {
                if (list.isEmpty) {
                  return const EmptyState(
                    icon: Icons.no_transfer,
                    title: 'No services available',
                    message: 'SLIDE is not operating in this area yet.',
                  );
                }
                final maxPassengers = list
                    .map((service) => service.maxPassengers)
                    .fold<int>(1, (current, value) => value > current ? value : current);
                return Column(
                  children: [
                    const SectionLabel('Currency'),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('USD  
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    if (state.quoteError != null) ...[
                      InlineError(state.quoteError!),
                      const SizedBox(height: 12),
                    ],
                    for (final service in list)
                      _ServiceTile(
                        service: service,
                        quote: state.quotes[service.id],
                        selected: state.selectedServiceId == service.id,
                        onTap: state.quotes.containsKey(service.id)
                            ? () => ref
                                .read(riderHomeProvider.notifier)
                                .selectService(service.id)
                            : null,
                      ),
                    const SizedBox(height: 6),
                    _PaymentRow(state: state),
                    const SizedBox(height: 16),
                    SlideButton(
                      label: state.selectedQuote == null
                          ? 'Waiting for fare…'
                          : 'SLIDE · ${Money.format(state.selectedQuote!.totalFare, state.selectedQuote!.currencyCode)}',
                      icon: Icons.arrow_forward,
                      onPressed: state.selectedQuote == null
                          ? null
                          : () => showBookingConfirmSheet(
                                context,
                                ref,
                                service: list.firstWhere(
                                  (s) => s.id == state.selectedServiceId,
                                ),
                                quote: state.selectedQuote!,
                                pickupLabel: state.pickupLabel,
                                dropoffLabel: state.dropoffLabel ?? 'Drop-off',
                              ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: Text(
                        'Fare confirmed before you book. No meters.',
                        style: text.bodySmall,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _LocationFields extends ConsumerWidget {
  const _LocationFields({required this.state});

  final HomeState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          Column(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                  color: AppColors.lime,
                  shape: BoxShape.circle,
                ),
              ),
              Container(
                width: 2,
                height: 26,
                color: AppColors.borderStrong,
              ),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.white, width: 2),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.pickupLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
                const Divider(height: 18),
                Text(
                  state.dropoffLabel ?? 'Tap the map or pick a destination',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: state.dropoffLabel == null
                        ? AppColors.textMuted
                        : AppColors.white,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Swap pickup and drop-off',
            onPressed: state.dropoff == null
                ? null
                : () => ref.read(riderHomeProvider.notifier).swap(),
            icon: const Icon(Icons.swap_vert, color: AppColors.textSecondary),
          ),
          if (state.dropoff != null)
            IconButton(
              tooltip: 'Clear destination',
              onPressed: () =>
                  ref.read(riderHomeProvider.notifier).clearDropoff(),
              icon: const Icon(Icons.close, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }
}

class _DestinationPicker extends ConsumerWidget {
  const _DestinationPicker({required this.saved});

  final List<SavedPlace> saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Saved places'),
        if (saved.isEmpty)
          Text(
            'Save a place from a completed trip to book it in one tap.',
            style: text.bodySmall,
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final place in saved)
                ActionChip(
                  avatar: Icon(
                    place.isHome
                        ? Icons.home_outlined
                        : (place.isWork
                            ? Icons.work_outline
                            : Icons.bookmark_border),
                    size: 16,
                    color: AppColors.lime,
                  ),
                  label: Text(place.label),
                  onPressed: () => ref
                      .read(riderHomeProvider.notifier)
                      .setDropoff(place.point, label: place.label),
                ),
            ],
          ),
        const SizedBox(height: 18),
        const SectionLabel('Popular in Beitbridge'),
        Column(
          children: [
            for (final landmark in beitbridgeLandmarks)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Icon(
                    landmark.kind == 'border'
                        ? Icons.flag_outlined
                        : Icons.place_outlined,
                    size: 17,
                    color: AppColors.textSecondary,
                  ),
                ),
                title: Text(landmark.label, style: text.titleMedium),
                trailing: const Icon(Icons.chevron_right,
                    size: 18, color: AppColors.textMuted),
                onTap: () => ref
                    .read(riderHomeProvider.notifier)
                    .setDropoff(landmark.point, label: landmark.label),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Tip: tap anywhere on the map to drop a pin.',
          style: text.bodySmall,
        ),
      ],
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.service,
    required this.quote,
    required this.selected,
    this.onTap,
  });

  final SlideService service;
  final FareQuote? quote;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppColors.lime : AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? AppColors.lime : AppColors.border,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.black.withValues(alpha: 0.1)
                        : AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    service.isShared
                        ? Icons.groups_outlined
                        : Icons.directions_car_outlined,
                    size: 20,
                    color: selected ? AppColors.black : AppColors.lime,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        service.name,
                        style: text.titleMedium?.copyWith(
                          color: selected ? AppColors.black : AppColors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        service.description ??
                            (service.isShared
                                ? 'Share the ride, pay less'
                                : '${service.maxPassengers} seats'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: selected
                              ? AppColors.black.withValues(alpha: 0.65)
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (quote == null)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  PriceTag(
                    amount: quote!.totalFare,
                    currency: quote!.currencyCode,
                    selected: selected,
                    caption: Fmt.distanceKm(quote!.distanceKm),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaymentRow extends ConsumerWidget {
  const _PaymentRow({required this.state});

  final HomeState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(enabledPaymentMethodsProvider);
    final settings = ref.watch(platformSettingsProvider).valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Payment'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final method in PaymentMethod.values)
              ChoiceChip(
                selected: state.paymentMethod == method,
                avatar: Icon(
                  method.icon,
                  size: 16,
                  color: state.paymentMethod == method
                      ? AppColors.black
                      : AppColors.textSecondary,
                ),
                label: Text(
                  enabled.contains(method)
                      ? method.label
                      : '${method.label} · soon',
                ),
                onSelected: enabled.contains(method)
                    ? (_) => ref
                        .read(riderHomeProvider.notifier)
                        .setPaymentMethod(method)
                    : null,
              ),
          ],
        ),
        if (settings != null && !settings.providerEnabled('ecocash')) ...[
          const SizedBox(height: 8),
          Text(
            'Digital payments activate once the provider approves SLIDE. '
            'Cash always works.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
),
                          selected: state.currencyCode == 'USD',
                          onSelected: (selected) {
                            if (selected) ref.read(riderHomeProvider.notifier).setCurrencyCode('USD');
                          },
                        ),
                        ChoiceChip(
                          label: const Text('ZAR  R'),
                          selected: state.currencyCode == 'ZAR',
                          onSelected: (selected) {
                            if (selected) ref.read(riderHomeProvider.notifier).setCurrencyCode('ZAR');
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const SectionLabel('Passengers'),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Remove passenger',
                          onPressed: state.passengerCount > 1
                              ? () => ref.read(riderHomeProvider.notifier).setPassengerCount(state.passengerCount - 1)
                              : null,
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text(
                          '${state.passengerCount}',
                          style: text.titleLarge,
                        ),
                        IconButton(
                          tooltip: 'Add passenger',
                          onPressed: state.passengerCount < maxPassengers
                              ? () => ref.read(riderHomeProvider.notifier).setPassengerCount(state.passengerCount + 1)
                              : null,
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                        const Spacer(),
                        Text('Maximum $maxPassengers', style: text.bodySmall),
                      ],
                    ),
                    if (state.quoting)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    if (state.quoteError != null) ...[
                      InlineError(state.quoteError!),
                      const SizedBox(height: 12),
                    ],
                    for (final service in list)
                      _ServiceTile(
                        service: service,
                        quote: state.quotes[service.id],
                        selected: state.selectedServiceId == service.id,
                        onTap: state.quotes.containsKey(service.id)
                            ? () => ref
                                .read(riderHomeProvider.notifier)
                                .selectService(service.id)
                            : null,
                      ),
                    const SizedBox(height: 6),
                    _PaymentRow(state: state),
                    const SizedBox(height: 16),
                    SlideButton(
                      label: state.selectedQuote == null
                          ? 'Waiting for fare…'
                          : 'SLIDE · ${Money.format(state.selectedQuote!.totalFare, state.selectedQuote!.currencyCode)}',
                      icon: Icons.arrow_forward,
                      onPressed: state.selectedQuote == null
                          ? null
                          : () => showBookingConfirmSheet(
                                context,
                                ref,
                                service: list.firstWhere(
                                  (s) => s.id == state.selectedServiceId,
                                ),
                                quote: state.selectedQuote!,
                                pickupLabel: state.pickupLabel,
                                dropoffLabel: state.dropoffLabel ?? 'Drop-off',
                              ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: Text(
                        'Fare confirmed before you book. No meters.',
                        style: text.bodySmall,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _LocationFields extends ConsumerWidget {
  const _LocationFields({required this.state});

  final HomeState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          Column(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                  color: AppColors.lime,
                  shape: BoxShape.circle,
                ),
              ),
              Container(
                width: 2,
                height: 26,
                color: AppColors.borderStrong,
              ),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.white, width: 2),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.pickupLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
                const Divider(height: 18),
                Text(
                  state.dropoffLabel ?? 'Tap the map or pick a destination',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: state.dropoffLabel == null
                        ? AppColors.textMuted
                        : AppColors.white,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Swap pickup and drop-off',
            onPressed: state.dropoff == null
                ? null
                : () => ref.read(riderHomeProvider.notifier).swap(),
            icon: const Icon(Icons.swap_vert, color: AppColors.textSecondary),
          ),
          if (state.dropoff != null)
            IconButton(
              tooltip: 'Clear destination',
              onPressed: () =>
                  ref.read(riderHomeProvider.notifier).clearDropoff(),
              icon: const Icon(Icons.close, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }
}

class _DestinationPicker extends ConsumerWidget {
  const _DestinationPicker({required this.saved});

  final List<SavedPlace> saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Saved places'),
        if (saved.isEmpty)
          Text(
            'Save a place from a completed trip to book it in one tap.',
            style: text.bodySmall,
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final place in saved)
                ActionChip(
                  avatar: Icon(
                    place.isHome
                        ? Icons.home_outlined
                        : (place.isWork
                            ? Icons.work_outline
                            : Icons.bookmark_border),
                    size: 16,
                    color: AppColors.lime,
                  ),
                  label: Text(place.label),
                  onPressed: () => ref
                      .read(riderHomeProvider.notifier)
                      .setDropoff(place.point, label: place.label),
                ),
            ],
          ),
        const SizedBox(height: 18),
        const SectionLabel('Popular in Beitbridge'),
        Column(
          children: [
            for (final landmark in beitbridgeLandmarks)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Icon(
                    landmark.kind == 'border'
                        ? Icons.flag_outlined
                        : Icons.place_outlined,
                    size: 17,
                    color: AppColors.textSecondary,
                  ),
                ),
                title: Text(landmark.label, style: text.titleMedium),
                trailing: const Icon(Icons.chevron_right,
                    size: 18, color: AppColors.textMuted),
                onTap: () => ref
                    .read(riderHomeProvider.notifier)
                    .setDropoff(landmark.point, label: landmark.label),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Tip: tap anywhere on the map to drop a pin.',
          style: text.bodySmall,
        ),
      ],
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.service,
    required this.quote,
    required this.selected,
    this.onTap,
  });

  final SlideService service;
  final FareQuote? quote;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppColors.lime : AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? AppColors.lime : AppColors.border,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.black.withValues(alpha: 0.1)
                        : AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    service.isShared
                        ? Icons.groups_outlined
                        : Icons.directions_car_outlined,
                    size: 20,
                    color: selected ? AppColors.black : AppColors.lime,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        service.name,
                        style: text.titleMedium?.copyWith(
                          color: selected ? AppColors.black : AppColors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        service.description ??
                            (service.isShared
                                ? 'Share the ride, pay less'
                                : '${service.maxPassengers} seats'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: selected
                              ? AppColors.black.withValues(alpha: 0.65)
                              : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (quote == null)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  PriceTag(
                    amount: quote!.totalFare,
                    currency: quote!.currencyCode,
                    selected: selected,
                    caption: Fmt.distanceKm(quote!.distanceKm),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaymentRow extends ConsumerWidget {
  const _PaymentRow({required this.state});

  final HomeState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(enabledPaymentMethodsProvider);
    final settings = ref.watch(platformSettingsProvider).valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Payment'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final method in PaymentMethod.values)
              ChoiceChip(
                selected: state.paymentMethod == method,
                avatar: Icon(
                  method.icon,
                  size: 16,
                  color: state.paymentMethod == method
                      ? AppColors.black
                      : AppColors.textSecondary,
                ),
                label: Text(
                  enabled.contains(method)
                      ? method.label
                      : '${method.label} · soon',
                ),
                onSelected: enabled.contains(method)
                    ? (_) => ref
                        .read(riderHomeProvider.notifier)
                        .setPaymentMethod(method)
                    : null,
              ),
          ],
        ),
        if (settings != null && !settings.providerEnabled('ecocash')) ...[
          const SizedBox(height: 8),
          Text(
            'Digital payments activate once the provider approves SLIDE. '
            'Cash always works.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
