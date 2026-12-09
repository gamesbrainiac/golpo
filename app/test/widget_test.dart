import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart';

void main() {
  testWidgets('App root launches into the Library tab', (tester) async {
    await pumpGolpoApp(tester);

    expect(screenHeading('Library'), findsOneWidget);
    expect(destinationLabel('Search'), findsOneWidget);
  });
}
