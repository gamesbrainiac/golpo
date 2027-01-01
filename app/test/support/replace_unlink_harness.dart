// Shared pieces of the replace / unlink tests (task TXT-121 of
// add-companion-texts): a text link, a settings store in memory and the
// player tab seam of the companion link watcher.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/player/recap/recap_availability.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/companion_text/fake_card_port.dart';

/// A device text of [title] linked to book `b1`.
CompanionTextLink textLink(
  String title, {
  int size = 1100000,
  TextFormat format = TextFormat.epub,
}) => CompanionTextLink(
  id: 't1',
  bookId: 'b1',
  format: format,
  title: title,
  authors: '',
  language: null,
  sourceKind: TextSourceKind.device,
  pluginId: null,
  pluginItemId: null,
  size: size,
  sha256: 'abc',
  convertedVersion: 1,
  wholeBookEstimate: false,
  importedAt: DateTime.utc(2026, 12, 22),
);

/// A [SettingsStore] in memory.
final class MemorySettingsStore implements SettingsStore {
  final values = <String, String>{};
  final _changes = StreamController<String>.broadcast();

  /// While true nothing is stored, as in a database that is locked.
  bool failWrites = false;

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    if (failWrites) throw StateError('the database is locked');
    values[key] = value;
    _changes.add(key);
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
    _changes.add(key);
  }

  @override
  Stream<String?> watchString(String key) async* {
    yield values[key];
    yield* _changes.stream.where((k) => k == key).map((_) => values[key]);
  }

  @override
  Future<Map<String, String>> readAll() async => {...values};

  @override
  Future<int?> getInt(String key) async => int.tryParse(values[key] ?? '');

  @override
  Future<void> setInt(String key, int value) => setString(key, '$value');

  @override
  Future<bool?> getBool(String key) async => switch (values[key]) {
    'true' => true,
    'false' => false,
    _ => null,
  };

  @override
  Future<void> setBool(String key, bool value) => setString(key, '$value');

  @override
  Future<double?> getDouble(String key) async =>
      double.tryParse(values[key] ?? '');

  @override
  Future<void> setDouble(String key, double value) => setString(key, '$value');
}

/// One book's player tab on a fake card port and an in-memory store: what
/// task 2.15's player will read.
final class PlayerTabRig {
  PlayerTabRig(CompanionCardState initial)
    : port = FakeCardPort(initial),
      store = MemorySettingsStore() {
    container = ProviderContainer(
      overrides: [
        companionTextCardPortProvider.overrideWithValue(port),
        playerTabStoreProvider.overrideWith(
          (ref) async => PlayerTabStore(store),
        ),
        // No AI server is set up.
        recapAvailableProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    // The player of the book is open: it watches the link and reads the tab.
    container
      ..listen(companionLinkWatcherProvider(bookId), (_, _) {})
      ..listen(effectivePlayerTabProvider(bookId), (_, _) {})
      ..listen(textSwitchVisibleProvider(bookId), (_, _) {});
  }

  static const bookId = 'b1';
  final FakeCardPort port;
  final MemorySettingsStore store;
  late final ProviderContainer container;

  PlayerTab get tab => container.read(effectivePlayerTabProvider(bookId));
  bool get switchVisible => container.read(textSwitchVisibleProvider(bookId));

  /// What the player does when the user picks Text.
  Future<void> selectText() => container
      .read(playerTabControllerProvider)
      .select(bookId, PlayerTab.text);

  /// Lets the streams deliver.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }
}

PlayerTabRig? _tabRig;

/// The tab rig of this test (a fresh one per test).
PlayerTabRig playerTabRig([
  CompanionCardState initial = const CardLinked(dracula),
]) {
  if (_tabRig == null) addTearDown(() => _tabRig = null);
  return _tabRig ??= PlayerTabRig(initial);
}

/// Waits (real time) until [done], pumping the widgets in between.
Future<void> settleReal(
  WidgetTester tester,
  bool Function() done, {
  int tries = 200,
}) async {
  for (var i = 0; i < tries && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
}

/// Waits (real time) until [done] answers true, pumping in between: the
/// card's flows run in the test's fake-async zone and only move on a pump.
Future<void> untilReal(
  WidgetTester tester,
  Future<bool> Function() done, {
  int tries = 400,
}) async {
  for (var i = 0; i < tries; i++) {
    if ((await tester.runAsync(done)) ?? false) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  throw TimeoutException('condition not met');
}

/// The card port of the replace scenarios: the real "Add a file" flow over
/// the scenario's fake picker and gateway, and the REAL replace question on
/// the app's root navigator.
final class ReplaceCardPort implements CompanionTextCardPort {
  ReplaceCardPort(this.flow, this.state);

  final AddTextFile flow;
  final CompanionCardState state;

  /// Set once the app is up: the scope's own confirmations.
  late CompanionTextConfirmations confirmations;

  /// The text the book is linked to, as the service would hand it over.
  late CompanionTextLink current;

  @override
  Stream<CompanionCardState> watch(String bookId) => Stream.value(state);

  @override
  Future<CardActionResult> change(String bookId) => flow.replace(
    bookId,
    confirm: (file) => confirmations.replace(current, file),
  );

  @override
  Future<CardActionResult> addFile(String bookId) => flow.run(bookId);

  @override
  Future<CardActionResult> findText(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> fixMissingFile(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> unlink(String bookId, UnlinkChoice choice) async =>
      CardActionResult.notAvailable;

  @override
  Future<void> cancel(String bookId) => flow.cancel(bookId);

  @override
  Future<void> dismissError(String bookId) async => flow.dismissError(bookId);
}

/// Lets the tab streams deliver inside a widget test.
Future<void> settleTabs(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}
