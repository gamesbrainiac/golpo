import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Carmilla'} from {'Fast Store'} is open and the plugin has no account capability
Future<void> theBookDetailScreenOfFromIsOpenAndThePluginHasNoAccountCapability(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  bookScenario.account = const AcquisitionAccount.none();
  await openBookDetail(tester, title: param1, source: param2);
}
