import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slide/features/auth/presentation/policy_links.dart';

void main() {
  testWidgets('policy links fit on a narrow screen', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
      body: SizedBox(width: 260, child: PolicyLinks()),
    )));
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Terms of Service'), findsOneWidget);
    expect(find.text('Account deletion'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
