import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/app.dart';

void main() {
  testWidgets('App launches and shows splash screen', (WidgetTester tester) async {
    await tester.pumpWidget(GeckoApp());
    await tester.pump();

    // Splash screen should show app name
    expect(find.text('Gecko'), findsOneWidget);
    expect(find.text('3D Space Scanner'), findsOneWidget);
  });
}
