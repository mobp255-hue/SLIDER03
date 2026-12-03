import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slide/core/theme/app_theme.dart';
import 'package:slide/core/widgets/slide_logo.dart';

void main() {
  testWidgets('brand logo renders', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(body: SlideLogo(size: 64)),
      ),
    );
    expect(find.byType(SlideLogo), findsOneWidget);
  });
}
