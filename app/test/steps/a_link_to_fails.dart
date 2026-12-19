import 'package:flutter_test/flutter_test.dart';

/// Usage: a link to {'Dracula'} fails
Future<void> aLinkToFails(WidgetTester tester, String param1) async {
  throw UnimplementedError('Step not implemented: a link to "Dracula" fails');
}
