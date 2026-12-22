// Shared state of the Companion text card scenarios (task TXT-114): which
// library book is on screen and the fake port that holds the card's state.
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' show Key, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_card.dart';
import 'package:golpo/platform/text_picker/fake_text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/book_detail/library_book_harness.dart';
import '../features/companion_text/add_file_card_port.dart';
import '../features/companion_text/fake_card_port.dart';
import '../features/companion_text/fake_text_link_gateway.dart';

/// The card scenario of the running test.
class CardScenario {
  /// The audiobook's title.
  String bookTitle = 'Dracula';

  /// The state the card starts in.
  final port = FakeCardPort();

  /// The picker and the link gateway of the "Add a file" scenarios.
  final picker = FakeTextFilePicker();
  final gateway = FakeTextLinkGateway();

  /// The real "Add a file" flow over them.
  late final flow = AddTextFileUseCase(picker: picker, gateway: gateway);

  /// Whether the card's port is the real flow instead of [port].
  bool useAddFileFlow = false;

  /// The book, once seeded.
  LibraryBook? book;

  /// The node a screen reader focused.
  SemanticsNode? focused;
}

CardScenario? _scenario;

/// The scenario of this test (a fresh one per test).
CardScenario get cardScenario {
  if (_scenario == null) {
    addTearDown(() => _scenario = null);
  }
  return _scenario ??= CardScenario();
}

/// Seeds the audiobook and sets the card's state before the screen opens.
Future<void> seedCardBook(String title, CompanionCardState state) async {
  cardScenario
    ..bookTitle = title
    ..book = await seedChapteredBook(title: title)
    ..port.emit(state);
}

/// Opens the book's detail screen with the scenario's port under the card.
Future<void> openCardBook(WidgetTester tester) => openLibraryBook(
  tester,
  cardScenario.book!,
  overrides: [
    companionTextCardPortProvider.overrideWithValue(
      cardScenario.useAddFileFlow
          ? AddFileCardPort(cardScenario.flow)
          : cardScenario.port,
    ),
  ],
);

/// Brings [key] on screen and returns its size.
Future<Size> cardActionSize(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pump();
  return tester.getSize(find.byKey(key));
}

const cardActionKeys = [
  companionReadKey,
  companionChangeKey,
  companionUnlinkKey,
];

/// Opens the book's screen with the real "Add a file" flow and taps "Add a
/// file"; the fake picker and gateway answer as the scenario set them.
Future<void> tapAddFile(WidgetTester tester) async {
  cardScenario.useAddFileFlow = true;
  await openCardBook(tester);
  await tester.ensureVisible(find.byKey(companionAddFileKey));
  await tester.pump();
  await tester.tap(find.byKey(companionAddFileKey));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
