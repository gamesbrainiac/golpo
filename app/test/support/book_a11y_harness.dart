// Helpers for the book detail accessibility steps (task SRD-213 of
// add-search-and-downloads): what a screen reader reads in order, and the
// 5000 character description of the "sticky action" scenario.
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show FilledButton;

/// What a screen reader reads from the screen, in traversal order, one node
/// per line. Needs the semantics tree on (a screen reader is on).
String traversalText(WidgetTester tester) => [
  for (final n in tester.semantics.simulatedAccessibilityTraversal()) n.label,
].join('\n');

/// The semantics node of the filled button inside the widget with [key].
SemanticsNode buttonNode(WidgetTester tester, Key key) => tester.getSemantics(
  find.descendant(of: find.byKey(key), matching: find.byType(FilledButton)),
);

/// A description of exactly [length] characters made of whole sentences.
String descriptionOfLength(int length) {
  const sentence = 'A tale of a count in Transylvania. ';
  final text = List.filled(length ~/ sentence.length + 1, sentence).join();
  return text.substring(0, length);
}

/// What the last "a screen reader traverses the book detail screen" read.
String? bookTraversal;
