import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/driver/state/driver_state.dart';
import 'router/app_router.dart';
import 'services/notification_service.dart';
import 'theme/app_theme.dart';

class SlideApp extends ConsumerWidget {
  const SlideApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(pushNotificationLifecycleProvider);
    // Keep the session-scoped pump observed even off the dashboard; an auth
    // change must dispose the old foreground GPS subscription immediately.
    ref.watch(driverLocationPumpProvider);

    ref.listen(notificationTapEventsProvider, (_, next) {
      if (next.hasValue) {
        ref.read(routerProvider).go('/notifications');
      }
    });

    return MaterialApp.router(
      title: 'SLIDE',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
