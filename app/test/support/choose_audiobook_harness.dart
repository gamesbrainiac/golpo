// The "Choose an audiobook" sheet over fakes, for its widget test and its BDD
// steps (task TXT-120): the Search tab with a texts plugin answering one text,
// a fake library port, a fake Link a text port and fake confirmations.
import 'package:flutter/widgets.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/choose/choose_audiobook_port.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/companion_text/fake_link_text_port.dart';
import 'plugin_ui_harness.dart';
import 'search_a11y_harness.dart';
import 'search_harness.dart';
import 'shell_harness.dart';

/// A library port that answers what the test holds.
class FakeChoosePort implements ChooseAudiobookPort {
  FakeChoosePort(this.data);

  ChooseAudiobookData data;
  Object? error;
  var loads = 0;

  @override
  Future<ChooseAudiobookData> load() async {
    loads++;
    if (error != null) throw error!;
    return data;
  }
}

/// A book of the fake library.
ChooseBook chooseBook(
  String id,
  String title, {
  String? author,
  ChooseBookTextState state = ChooseBookTextState.none,
}) => ChooseBook(id: id, title: title, author: author, state: state);

/// The scenario of the running test.
class ChooseScenario {
  late FakeChoosePort port;
  late FakeLinkTextPort link;
  final confirm = FakeConfirmations();

  /// The id of the book of each title the scenario seeded.
  final ids = <String, String>{};
}

ChooseScenario? _scenario;

/// The scenario of this test (a fresh one per test).
ChooseScenario get chooseScenario {
  if (_scenario == null) addTearDown(() => _scenario = null);
  return _scenario ??= ChooseScenario();
}

/// Opens the Search tab with the text [items] of [source] shown (the first is
/// the one tests tap), over the fake library [data].
Future<void> openChooseSearch(
  WidgetTester tester, {
  required ChooseAudiobookData data,
  List<TextItem>? items,
  String source = 'Project Gutenberg',
  bool dark = true,
  bool narrow = false,
  double height = 640,
}) async {
  final s = chooseScenario;
  s.port = FakeChoosePort(data);
  s.link = FakeLinkTextPort(
    theBook: const LinkTextBook(id: 'x', title: 'x'),
  );
  addTearDown(s.link.close);
  addTextsPlugin(source);
  final shown = items ?? [textItem('g345')];
  searchScenario.textPort.handlers[pluginScenario.plugin(source).id] = (
    _,
  ) async => textPageOf(shown);
  searchScenario.shownTitle = shown.first.title;
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  if (narrow) useNarrowPhone(tester, height: height);
  await pumpGolpoApp(
    tester,
    location: AppRoutes.search,
    overrides: [
      ...searchScenario.overrides(recordOpened: false),
      chooseAudiobookPortProvider.overrideWithValue(s.port),
      linkTextPortProvider.overrideWithValue(s.link),
      companionTextConfirmationsProvider.overrideWithValue(s.confirm),
    ],
  );
  await typeQuery(tester, 'dracula');
}
