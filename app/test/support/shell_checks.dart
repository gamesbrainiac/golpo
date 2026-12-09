import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/golpo_navigation_bar.dart';
import 'package:golpo/shell/golpo_navigation_rail.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';
import 'shell_harness.dart';

/// The window rectangle left after the system insets of the current device.
Rect safeRect(WidgetTester tester) {
  final size = tester.view.physicalSize;
  final insets = device.insets;
  return Rect.fromLTRB(
    insets.left,
    insets.top,
    size.width - insets.right,
    size.height - insets.bottom,
  );
}

/// Expects the leading rail, with all four destinations stacked in order, and
/// no bottom bar.
void expectRailShown(WidgetTester tester) {
  expect(find.byType(GolpoNavigationBar), findsNothing, reason: 'bottom bar');
  final rail = find.byType(GolpoNavigationRail);
  expect(rail, findsOneWidget);
  final railRect = tester.getRect(rail);
  final window = tester.view.physicalSize;
  expect(railRect.left, 0, reason: 'rail starts at the leading edge');
  expect(railRect.top, 0);
  expect(railRect.bottom, window.height, reason: 'rail spans the full height');

  var previousBottom = double.negativeInfinity;
  for (final d in primaryDestinations) {
    final item = tester.getRect(navDestination(d.label));
    expect(
      railRect.contains(item.center),
      isTrue,
      reason: '${d.label} is inside the rail',
    );
    expect(item.top, greaterThanOrEqualTo(previousBottom - 0.01));
    previousBottom = item.bottom;
  }
  // The screen content sits to the right of the rail.
  expect(
    tester.getRect(find.byKey(const ValueKey('shell-content'))).left,
    greaterThanOrEqualTo(railRect.right),
  );
}

/// Expects the bottom bar, with all four destinations side by side, and no
/// rail.
void expectBarShown(WidgetTester tester) {
  expect(find.byType(GolpoNavigationRail), findsNothing, reason: 'rail');
  final bar = find.byType(GolpoNavigationBar);
  expect(bar, findsOneWidget);
  final barRect = tester.getRect(bar);
  expect(barRect.bottom, tester.view.physicalSize.height);
  var previousRight = double.negativeInfinity;
  for (final d in primaryDestinations) {
    final item = tester.getRect(navDestination(d.label));
    expect(barRect.contains(item.center), isTrue);
    expect(item.left, greaterThanOrEqualTo(previousRight - 0.01));
    previousRight = item.right;
  }
}

/// Expects every destination target to be at least [width] by [height].
void expectTapTargets(WidgetTester tester, num width, num height) {
  for (final d in primaryDestinations) {
    final size = tester.getSize(navDestination(d.label));
    expect(
      size.width,
      greaterThanOrEqualTo(width),
      reason: '${d.label} target width',
    );
    expect(
      size.height,
      greaterThanOrEqualTo(height),
      reason: '${d.label} target height',
    );
  }
}

/// Expects that every destination can be tapped and then shows its screen.
Future<void> expectAllDestinationsReachable(WidgetTester tester) async {
  for (final label in ['Search', 'Downloads', 'Settings', 'Library']) {
    final target = navDestination(label);
    final rect = tester.getRect(target);
    final window = Offset.zero & tester.view.physicalSize;
    expect(window.contains(rect.center), isTrue, reason: '$label is on screen');
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(screenHeading(label), findsWidgets, reason: 'tapped $label');
    expect(find.byKey(navIndicatorKey(label)), findsOneWidget);
  }
}

/// Expects that nothing in the shell is clipped by its box or overlaps other
/// text, and that no layout overflow was reported.
void expectNoClippedOrOverlappingText(WidgetTester tester) {
  expect(tester.takeException(), isNull, reason: 'layout overflow');

  final window = Offset.zero & tester.view.physicalSize;
  for (final d in primaryDestinations) {
    final label = find.descendant(
      of: navDestination(d.label),
      matching: find.text(d.label),
    );
    final box = tester.getRect(navDestination(d.label));
    final text = tester.getRect(label);
    expect(
      box.inflate(0.5).expandToInclude(text),
      box.inflate(0.5),
      reason: '${d.label} label inside its target',
    );
    expect(
      window.expandToInclude(text),
      window,
      reason: '${d.label} on screen',
    );
    final paragraph = tester.renderObject<RenderParagraph>(label);
    expect(
      paragraph.didExceedMaxLines,
      isFalse,
      reason: '${d.label} label ellipsized',
    );
  }

  // Screen content scrolls, so only its visible part counts; the navigation
  // texts must be visible whole (checked above).
  final content = tester.getRect(find.byKey(const ValueKey('shell-content')));
  final navTexts = {
    for (final d in primaryDestinations)
      ...find
          .descendant(of: navDestination(d.label), matching: find.byType(Text))
          .evaluate(),
  };
  final texts = find.byType(Text);
  final rects = [
    for (final element in texts.evaluate())
      if (tester.getRect(find.byElementPredicate((e) => e == element))
          case final r)
        navTexts.contains(element) ? r : r.intersect(content),
  ].where((r) => r.width > 0 && r.height > 0).toList();
  for (var i = 0; i < rects.length; i++) {
    for (var j = i + 1; j < rects.length; j++) {
      expect(
        rects[i].deflate(1).overlaps(rects[j].deflate(1)),
        isFalse,
        reason: 'text ${rects[i]} overlaps text ${rects[j]}',
      );
    }
  }
}

/// Expects that every destination target, every text and every button lies
/// inside the safe area, away from the cutout and the gesture bar.
///
/// Only the rail and bar backgrounds may reach under an inset.
void expectNothingUnderInsets(WidgetTester tester) {
  final safe = safeRect(tester);
  final finders = {
    for (final d in primaryDestinations) d.label: navDestination(d.label),
    'text': find.byType(Text),
    'button': find.byType(FilledButton),
  };
  for (final MapEntry(:key, :value) in finders.entries) {
    for (var i = 0; i < value.evaluate().length; i++) {
      var rect = tester.getRect(value.at(i));
      if (key == 'text' || key == 'button') {
        // Scrolling content is clipped to its viewport, which sits inside the
        // safe area, so only the visible part can be obscured.
        final scrollable = find.ancestor(
          of: value.at(i),
          matching: find.byType(Scrollable),
        );
        if (scrollable.evaluate().isNotEmpty) {
          rect = rect.intersect(tester.getRect(scrollable.first));
        }
      }
      expect(
        safe.inflate(0.01).expandToInclude(rect),
        safe.inflate(0.01),
        reason: '$key #$i $rect is inside the safe area $safe',
      );
    }
  }
}
