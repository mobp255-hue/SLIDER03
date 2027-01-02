import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'router/app_router.dart';
import 'services/notification_service.dart';
import 'theme/app_theme.dart';

class SlideApp extends ConsumerWidget {
  const SlideApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(pushNotificationLifecycleProvider);

    ref.listen(notificationTapEventsProvider, (_, next) {
      if (next.hasValue) {
        ref.read(routerProvider).go(next.requireValue);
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
