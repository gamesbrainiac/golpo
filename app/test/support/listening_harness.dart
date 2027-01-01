import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart' show Key, Scrollable;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/platform/listening/speech_window_recogniser_provider.dart';
import 'package:golpo/platform/system_settings/system_settings_opener.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show Text;

import 'library_harness.dart';
import 'player_ui_harness.dart';
import 'settings_section.dart';
import 'shell_harness.dart';

FakeSpeechWindowRecogniser? _recogniser;
bool _shown = false;
bool _android = false;
_CountingSettingsOpener? _opener;

/// The device's speech recognition in the running test: ready for every
/// language until a step says otherwise. Put under the app by
/// [listeningOverrides].
FakeSpeechWindowRecogniser get testRecogniser {
  if (_recogniser == null) {
    _recogniser = FakeSpeechWindowRecogniser();
    _shown = false;
    _android = false;
    _opener = _CountingSettingsOpener();
    addTearDown(() {
      _recogniser = null;
      _shown = false;
      _opener = null;
      prepareGate = null;
      supportByLanguage.clear();
      supportAsked = 0;
    });
  }
  return _recogniser!;
}

/// How often the app's page in the system settings was opened in this test.
int get listeningSettingsOpened =>
    (_opener ??= _CountingSettingsOpener()).opened;

/// Makes the Settings screen show the listening switch, as on an iPhone. Call
/// it before the app is pumped.
void showListeningSwitch() {
  testRecogniser;
  _shown = true;
}

/// The same as on Android 13 and later, where the system asks for the
/// microphone. Call it before the app is pumped.
void showListeningSwitchOfAndroid() {
  showListeningSwitch();
  _android = true;
}

/// The overrides of the running test; part of `libraryOverrides`. Without
/// [showListeningSwitch] Settings has no switch, as before Android 13.
List<Override> listeningOverrides() {
  if (_recogniser == null) return const [];
  return [
    speechWindowRecogniserProvider.overrideWithValue(
      _GatedRecogniser(_recogniser!),
    ),
    listeningSwitchShownProvider.overrideWithValue(_shown),
    listeningOnAndroidProvider.overrideWithValue(_android),
    listeningLanguageProvider.overrideWithValue('en-US'),
    systemSettingsOpenerProvider.overrideWithValue(_opener!),
  ];
}

/// What `support` answers for a language, where the test wants one language
/// to differ from the rest. Cleared after each test.
final Map<String, SpeechSupport> supportByLanguage = {};

/// How often the running test asked the device what it can do.
int supportAsked = 0;

/// Set it to hold the answer of `prepare` (the permission question or the
/// language data load) until the test completes it.
Completer<void>? prepareGate;

/// The fake recogniser, whose `prepare` can be held by [prepareGate].
final class _GatedRecogniser implements SpeechWindowRecogniser {
  _GatedRecogniser(this._inner);

  final FakeSpeechWindowRecogniser _inner;

  @override
  Future<SpeechSupport> support(String language) async {
    supportAsked++;
    return supportByLanguage[language] ?? await _inner.support(language);
  }

  @override
  Future<SpeechSupport> prepare(
    String language, {
    Set<String> languagesInUse = const {},
    bool mayAskForMicrophone = false,
  }) async {
    await prepareGate?.future;
    return _inner.prepare(
      language,
      languagesInUse: languagesInUse,
      mayAskForMicrophone: mayAskForMicrophone,
    );
  }

  @override
  Future<SpeechWindowResult> recognise(SpeechWindowRequest request) =>
      _inner.recognise(request);

  @override
  Future<void> cancel() => _inner.cancel();

  @override
  Future<DeviceLoad> load() => _inner.load();
}

final class _CountingSettingsOpener implements SystemSettingsOpener {
  int opened = 0;

  @override
  Future<bool> openAppSettings() async {
    opened++;
    return true;
  }
}

/// Opens the page of the section in Settings and scrolls the listening switch into view. Unless
/// [asInstalled], a listener who has not chosen yet has turned the switch off
/// before, so that a test can turn it on.
Future<void> openListeningSettings(
  WidgetTester tester, {
  bool asInstalled = false,
}) async {
  showListeningSwitch();
  if (!asInstalled && !golpoAppPumped) {
    await testLibrary.ready;
    final setting = ListeningSetting(DriftSettingsStore(testLibrary.db));
    if (await setting.choice() == ListeningChoice.unasked) {
      await setting.setOn(on: false);
    }
  }
  await ensureGolpoApp(tester);
  await openSettingsSection(tester, SettingsSection.listening);
  await tester.scrollUntilVisible(
    find.byKey(listeningSwitchKey),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

/// Whether the switch reads as on, by its semantics.
bool listeningSwitchIsOn(WidgetTester tester) =>
    spokenText(nodeOf(tester, listeningSwitchKey)).endsWith(', on');

/// The text of the status line, or null when there is none.
String? listeningStatusText(WidgetTester tester) {
  final finder = find.byKey(listeningStatusKey);
  return finder.evaluate().isEmpty ? null : tester.widget<Text>(finder).data;
}

/// Taps the switch and lets everything settle.
Future<void> tapListeningSwitch(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(listeningSwitchKey));
  // Its top left, not its centre: at 200 % text on a small phone the row is
  // taller than the window.
  await tester.tapAt(
    tester.getTopLeft(find.byKey(listeningSwitchKey)) + const Offset(24, 24),
  );
  await tester.pumpAndSettle();
}

var _linked = 0;

/// Links a text in [language] to a new audiobook of the library, as the
/// switch sees it when it asks about the languages of the texts.
Future<void> linkTextInLanguage(String language) async {
  await testLibrary.ready;
  final book = await testLibrary.addBook('Book ${++_linked}');
  final db = testLibrary.db;
  await db
      .into(db.companionTexts)
      .insert(
        CompanionTextsCompanion.insert(
          id: 'text-$_linked',
          bookId: Value(book.id),
          format: 'epub',
          title: 'T$_linked',
          language: Value(language),
          sourceKind: 'device',
          size: 1,
          sha256: 'x$_linked',
          convertedVersion: 1,
          importedAt: DateTime.utc(2026, 1, 1),
        ),
      );
}

/// Taps the button [key] of the explanation, brought up from below the page's
/// end, so that the switch above it stays on the page.
Future<void> tapExplanationButton(WidgetTester tester, Key key) async {
  await Scrollable.ensureVisible(tester.element(find.byKey(key)), alignment: 1);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}
