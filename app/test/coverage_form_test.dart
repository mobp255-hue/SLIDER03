import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slide/features/admin/presentation/coverage_form.dart';

void main() {
  testWidgets('service area form validates before contacting Supabase',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
            home:
                Scaffold(body: SingleChildScrollView(child: CoverageForm())))));
    await tester.tap(find.text('Add service coverage'));
    await tester.pumpAndSettle();
    expect(find.text('Base currency'), findsOneWidget);
    await tester.ensureVisible(find.text('Add service area'));
    await tester.tap(find.text('Add service area'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a town or city.'), findsOneWidget);
    expect(find.textContaining('Enter a value between'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}
