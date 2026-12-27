import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slide/core/models/driver.dart';
import 'package:slide/core/models/enums.dart';
import 'package:slide/core/supabase/supabase_providers.dart';
import 'package:slide/core/theme/app_theme.dart';
import 'package:slide/features/driver/presentation/driver_earnings_screen.dart';
import 'package:slide/features/driver/state/driver_state.dart';
import 'package:slide/features/rider/state/rider_home_controller.dart';
import 'package:latlong2/latlong.dart';

import 'earnings_test.dart' show earning;
import 'service_coverage_test.dart' show area;

void main() {
  testWidgets('USD and ZAR earnings can be inspected without mixing totals',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(null),
        myDriverProvider.overrideWith((ref) async => const DriverProfile(
              id: 'driver',
              userId: 'user',
              serviceAreaId: 'masvingo',
              status: DriverStatus.approved,
              fullName: 'Test driver',
              isOnline: false,
              isAvailable: false,
              ratingAvg: 5,
              ratingCount: 1,
              completedTrips: 2,
            )),
        driverEarningsProvider.overrideWith((ref) async => [
              earning(gross: 40, currency: 'ZAR'),
              earning(gross: 5, currency: 'USD'),
            ]),
        serviceAreasProvider.overrideWith(
            (ref) async => [area('masvingo', const LatLng(-20.07, 30.83))]),
      ],
      child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: DriverEarningsScreen())),
    ));
    await tester.pumpAndSettle();
    final zar = find.widgetWithText(ChoiceChip, 'ZAR');
    final usd = find.widgetWithText(ChoiceChip, 'USD');
    expect(tester.widget<ChoiceChip>(zar).selected, isTrue);
    expect(find.text('R40.00'), findsWidgets);
    await tester.tap(usd);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(usd).selected, isTrue);
    expect(find.text(r'$5.00'), findsWidgets);
    expect(find.text(r'$45.00'), findsNothing);
  });
}
