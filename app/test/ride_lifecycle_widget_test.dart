import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slide/core/models/booking.dart';
import 'package:slide/core/models/enums.dart';
import 'package:slide/core/theme/app_theme.dart';
import 'package:slide/features/driver/data/driver_repository.dart';
import 'package:slide/features/driver/presentation/driver_dashboard_screen.dart';
import 'package:slide/features/rider/state/rider_home_controller.dart';

BookingDetail booking(BookingStatus status) => BookingDetail(
      booking: Booking(
        id: 'test-ride',
        reference: 'SLIDE-TEST',
        riderId: 'test-rider',
        serviceId: 'test-service',
        serviceAreaId: 'test-area',
        status: status,
        paymentMethod: PaymentMethod.cash,
        currencyCode: 'USD',
        fareTotal: 5,
        distanceKm: 3,
        pickupLat: -22.21,
        pickupLng: 30,
        dropoffLat: -22.20,
        dropoffLng: 30.01,
        passengerCount: 2,
        isShared: false,
        requestedAt: DateTime.now(),
        dispatchMode: 'manual',
        luggageRequired: true,
        luggagePieces: 1,
        luggageWeightKg: 3,
      ),
    );

void main() {
  test('dismissed terminal rides do not block the next booking', () {
    final complete = booking(BookingStatus.completed);
    expect(visibleBooking(complete, {}), same(complete));
    expect(visibleBooking(complete, {'test-ride'}), isNull);
    expect(visibleBooking(booking(BookingStatus.cancelled), {'test-ride'}),
        isNull);
    final active = booking(BookingStatus.inProgress);
    expect(visibleBooking(active, {'test-ride'}), same(active));
  });

  testWidgets('driver cannot decline or accept again during an accepted action',
      (tester) async {
    final pending = Completer<void>();
    var accepts = 0;
    var declines = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: DriverOfferCard(
          offer: DriverOffer(
            detail: booking(BookingStatus.searching),
            expiresAt: DateTime.now().add(const Duration(minutes: 2)),
            distanceKm: 1,
          ),
          onAccept: () async {
            accepts++;
            await pending.future;
          },
          onDecline: () async {
            declines++;
          },
        ),
      ),
    ));
    expect(find.textContaining('2 passengers'), findsOneWidget);
    expect(find.textContaining('to pickup'), findsOneWidget);
    expect(find.textContaining('Luggage: 1'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await tester.pump();
    expect(accepts, 1);
    final declineButton = tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Decline'));
    expect(declineButton.onPressed, isNull);
    pending.complete();
    await tester.pump();
    await tester.tap(find.text('Decline'));
    await tester.pump();
    expect(declines, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
