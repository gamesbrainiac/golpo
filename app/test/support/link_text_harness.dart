// The Link a text screen over fakes, for its widget test and its BDD steps
// (task TXT-117): the app on the screen's route with a fake port and fake
// confirmations, and the texts plugins of the search harness.
import 'package:flutter/widgets.dart' show Brightness, Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/companion_text/link/link_text_route.dart';

import '../features/book_detail/library_book_harness.dart';
import '../features/companion_text/fake_link_text_port.dart';
import 'search_a11y_harness.dart';
import 'search_harness.dart';
import 'shell_harness.dart';

/// The Link a text scenario of the running test.
class LinkScenario {
  /// The audiobook the screen is for, once seeded.
  String? bookId;
  String bookTitle = 'Dracula';
  String? bookAuthor = 'Bram Stoker';

  /// The fake port, once the screen is open.
  FakeLinkTextPort? port;
  final confirm = FakeConfirmations();

  /// The texts on the device when the screen opens (none by default).
  LinkTextDevice? device;

  /// The key of the result row a step put on screen.
  Key? resultKey;
}

LinkScenario? _scenario;

/// The scenario of this test (a fresh one per test).
LinkScenario get linkScenario {
  if (_scenario == null) addTearDown(() => _scenario = null);
  return _scenario ??= LinkScenario();
}

/// Seeds the audiobook of the scenario.
Future<void> seedLinkBook(String title, String? author) async {
  linkScenario
    ..bookTitle = title
    ..bookAuthor = author;
  linkScenario.bookId = (await seedChapteredBook(
    title: title,
    author: author,
  )).id;
}

/// Opens the app on the Link a text screen of the scenario's book (seeded
/// with [title] when none was) over the search scenario and a fake port.
Future<FakeLinkTextPort> openLinkScreen(
  WidgetTester tester, {
  String title = 'Dracula',
  LinkTextDevice? device,
  bool dark = true,
  bool narrow = false,
  double textScale = 2,
  double height = 640,
}) async {
  final s = linkScenario;
  if (s.bookId == null) await seedLinkBook(title, 'Bram Stoker');
  final port = s.port = FakeLinkTextPort(
    theBook: LinkTextBook(
      id: s.bookId!,
      title: s.bookTitle,
      author: s.bookAuthor,
    ),
    device: device ?? s.device,
  );
  addTearDown(port.close);
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  if (narrow) useNarrowPhone(tester, textScale: textScale, height: height);
  await pumpGolpoApp(
    tester,
    location: linkTextLocation(s.bookId!),
    overrides: [
      ...searchScenario.overrides(),
      linkTextPortProvider.overrideWithValue(port),
      companionTextConfirmationsProvider.overrideWithValue(s.confirm),
    ],
  );
  await tester.pumpAndSettle();
  return port;
}
