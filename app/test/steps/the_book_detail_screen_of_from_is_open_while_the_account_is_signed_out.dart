import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/book_detail_harness.dart';

/// Usage: the book detail screen of {'Dracula'} from {'Mock Store'} is open while the account is signed out
Future<void> theBookDetailScreenOfFromIsOpenWhileTheAccountIsSignedOut(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  bookScenario.account = const AcquisitionAccount.signedOut();
  await openBookDetail(tester, title: param1, source: param2);
}
