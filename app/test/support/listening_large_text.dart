// Every state of "Find my place" and of the switch in Settings at a given
// width and text size (locate-by-listening task 6.3, "Large text on a small
// phone"): what cannot be read or reached is collected as text.
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'listening_tab_harness.dart';

/// The size of the running scenario and what was found in it.
final class LargeTextCheck {
  LargeTextCheck(this.width, this.scale);

  final double width;
  final double scale;

  /// The states that were shown.
  final List<String> shown = [];

  /// What cannot be read or reached.
  final List<String> problems = [];

  Size get _size => Size(width, 568);

  /// Shows every state of the Text tab.
  Future<void> showTextTab(WidgetTester tester) async {
    Future<ListeningTabRig> open([
      SpeechSupport support = SpeechSupport.ready,
    ]) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
      return openListeningTab(
        tester,
        audio: 5,
        size: _size,
        textScale: scale,
        support: support,
      );
    }

    var tab = await open();
    await _check(tester, 'ready', listeningBarKey);
    tab.recogniser.answer = null;
    await tab.tap(tester, findMyPlaceKey);
    await _check(tester, 'listening', listeningBarKey);
    tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
    await tab.settle(tester);
    await _check(tester, 'found', listeningBarKey);

    tab = await open();
    tab.narrator = (_, _) => null;
    await tab.tap(tester, findMyPlaceKey);
    await _check(tester, 'not sure', listeningBarKey);

    tab = await open();
    tab.recogniser.unreliableFiles.add('/books/0.mp3');
    await tab.tap(tester, findMyPlaceKey);
    await _check(tester, 'unsuitable file', listeningBarKey);

    for (final support in SpeechSupport.values) {
      if (support == SpeechSupport.ready) continue;
      tab = await open(support);
      await tab.tap(tester, findMyPlaceKey);
      await _check(tester, support.name, listeningBarKey);
    }

    tab = await open();
    tab.narrator = (_, _) => (6, estimatedBlock);
    await tab.tap(tester, findMyPlaceKey);
    await _check(tester, 'another chapter', listeningBarKey);
    await tab.tap(tester, matchThisChapterKey);
    await _check(tester, 'matched', listeningBarKey);
  }

  /// Shows every state of the switch.
  Future<void> showSwitch(WidgetTester tester) async {
    final states = {
      'off': const ListeningSwitchState(on: false),
      'on': const ListeningSwitchState(on: true, support: SpeechSupport.ready),
      for (final step in ListeningStep.values)
        if (step != ListeningStep.idle)
          'switch ${step.name}': ListeningSwitchState(on: false, step: step),
      for (final support in SpeechSupport.values)
        if (support != SpeechSupport.ready)
          'switch on, ${support.name}': ListeningSwitchState(
            on: true,
            support: support,
          ),
    };
    for (final MapEntry(key: name, value: state) in states.entries) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            listeningSwitchShownProvider.overrideWithValue(true),
            listeningSwitchProvider.overrideWith(() => _Fixed(state)),
          ],
          child: MaterialApp(
            theme: GolpoTheme.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: ListeningSection(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await _check(tester, name, null);
    }
  }

  Future<void> _check(WidgetTester tester, String state, Key? part) async {
    shown.add(state);
    final root = part == null
        ? find.byType(ListeningSection)
        : find.byKey(part);
    final error = tester.takeException();
    if (error != null) problems.add('$state: $error');
    final texts = find.descendant(of: root, matching: find.byType(RichText));
    if (texts.evaluate().isEmpty) problems.add('$state: shows nothing');
    for (final element in texts.evaluate().toList()) {
      final box = element.renderObject! as RenderParagraph;
      final text = box.text.toPlainText();
      final left = box.localToGlobal(Offset.zero).dx;
      if (box.didExceedMaxLines ||
          left < 0 ||
          left + box.size.width > width + 0.5) {
        problems.add('$state: "$text" is cut off');
      }
      await tester.ensureVisible(find.byWidget(element.widget));
      await tester.pump();
    }
    final buttons = find.descendant(
      of: root,
      matching: find.byWidgetPredicate(
        (w) => w is TextButton || w.key == listeningSwitchKey,
      ),
    );
    if (buttons.evaluate().isEmpty) problems.add('$state: no action');
    for (final element in buttons.evaluate().toList()) {
      final button = find.byWidget(element.widget);
      await tester.ensureVisible(button);
      await tester.pump();
      final size = tester.getSize(button);
      if (size.width < 48 || size.height < 48) {
        problems.add('$state: ${element.widget.key} is $size');
      }
      final seen = tester.getRect(button).intersect(Offset.zero & _size);
      if (seen.width < 44 || seen.height < 44) {
        problems.add('$state: ${element.widget.key} cannot be reached');
      }
    }
  }
}

class _Fixed extends ListeningSwitchController {
  _Fixed(this._state);

  final ListeningSwitchState _state;

  @override
  Future<ListeningSwitchState> build() async => _state;

  @override
  Future<void> recheck() async {}
}

LargeTextCheck? _scenario;

/// The check of the running scenario.
LargeTextCheck get largeTextCheck => _scenario!;

/// Starts one for [width] points and [percent] text size.
void startLargeTextCheck(num width, num percent) {
  _scenario = LargeTextCheck(width.toDouble(), percent / 100);
  addTearDown(() => _scenario = null);
}
