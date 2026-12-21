import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Dracula'} from {'Mock Store'} is open with a balance of {3} credits
///
/// The signed-in account of the plugin holds the balance; the details offer
/// the title for 1 credit.
Future<void> theBookDetailScreenOfFromIsOpenWithABalanceOfCredits(
  WidgetTester tester,
  String param1,
  String param2,
  num param3,
) async {
  bookScenario.account = AcquisitionAccount.signedIn(balance: param3.toInt());
  await openBookDetail(tester, title: param1, source: param2);
}
