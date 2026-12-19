import 'package:flutter_test/flutter_test.dart';

/// Usage: the details call of {'Mock Store'} rejects with {'network'}
Future<void> theDetailsCallOfRejectsWith(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  throw UnimplementedError(
    'Step not implemented: the details call of "Mock Store" rejects with "network"',
  );
}
