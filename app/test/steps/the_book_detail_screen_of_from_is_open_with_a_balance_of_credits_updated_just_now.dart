import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Dracula'} from {'Mock Store'} is open with a balance of {2} credits updated just now
Future<void> theBookDetailScreenOfFromIsOpenWithABalanceOfCreditsUpdatedJustNow(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) async {
  bookScenario
    ..account = AcquisitionAccount.signedIn(balance: param3.toInt())
    ..accountUpdatedAt = bookScenario.clock.now();
  await openBookDetail(tester, title: param1, source: param2);
}
