// Shared by the estimate's accessibility test (task TXT-324 of add-companion-
// texts) and its BDD steps: the semantics tree of a reader whose audio is
// estimated to be in a paragraph, what a screen reader finds there, and the
// actions it performs.
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';

import 'auto_scroll_harness.dart';

export 'auto_scroll_harness.dart' show AutoScrollRigHelpers, FollowRig;

/// What a screen reader scenario of the estimate remembers.
class EstimateA11yScenario {
  EstimateA11yScenario(this.rig, this.handle);

  /// The open reader.
  final FollowRig rig;

  /// The semantics tree held for the screen reader.
  final SemanticsHandle handle;

  /// The paragraph the marker label was on when a step noted it.
  int? labelledBefore;

  /// The scroll offset when a step noted it.
  double? offsetBefore;

  /// Announcements made so far when a step noted it.
  int? saidBefore;
}

EstimateA11yScenario? _scenario;

/// The scenario of the running test, or null.
EstimateA11yScenario? get estimateA11yOrNull => _scenario;

/// The scenario of the running test.
EstimateA11yScenario get estimateA11y => _scenario!;

/// Opens a reader with an estimate and a screen reader (the semantics tree) on.
Future<EstimateA11yScenario> openEstimateA11y(
  WidgetTester tester, {
  Size size = const Size(360, 640),
  int positionMs = 5 * 60 * 1000,
}) async {
  final handle = tester.ensureSemantics();
  final rig = await openAutoScroll(tester, size: size, positionMs: positionMs);
  final scenario = EstimateA11yScenario(rig, handle);
  _scenario = scenario;
  addTearDown(() => _scenario = null);
  return scenario;
}

/// Releases the screen reader again (the last step of a scenario).
void releaseEstimateA11y() {
  _scenario?.handle.dispose();
}

/// Every semantics node of the screen in traversal order.
List<SemanticsNode> semanticsNodes(WidgetTester tester) => [
  ...collectAllSemanticsNodesFrom(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  ),
];

/// The nodes that say "Audio is about here".
List<SemanticsNode> markerNodes(WidgetTester tester) => [
  for (final n in semanticsNodes(tester))
    if (n.getSemanticsData().label.contains(readerMarkerLabel)) n,
];

/// The paragraph (zero-based block of the second text chapter) whose node
/// says "Audio is about here", or null when none does. Requires one.
int? labelledBlock(WidgetTester tester) {
  final nodes = markerNodes(tester);
  if (nodes.isEmpty) return null;
  expect(nodes, hasLength(1), reason: 'the label is on exactly one paragraph');
  final m = RegExp(r'C\d+P(\d+) ')
      .firstMatch(nodes.single.getSemanticsData().label);
  return m == null ? null : int.parse(m.group(1)!);
}

/// The labels of the custom actions of [node].
List<String> customActionLabels(SemanticsNode node) => [
  for (final id
      in node.getSemanticsData().customSemanticsActionIds ?? const <int>[])
    CustomSemanticsAction.getAction(id)!.label!,
];

/// Performs the custom action named [label] on [node], as a screen reader
/// does from its actions menu.
void performCustomAction(SemanticsNode node, String label) {
  final ids = node.getSemanticsData().customSemanticsActionIds ?? const <int>[];
  final id = ids.firstWhere(
    (i) => CustomSemanticsAction.getAction(i)!.label == label,
    orElse: () => fail('${node.getSemanticsData().label} offers no "$label"'),
  );
  node.owner!.performAction(
    node.id,
    SemanticsAction.customAction,
    CustomSemanticsAction.getIdentifier(CustomSemanticsAction.getAction(id)!),
  );
}

/// The node of the paragraph that carries "Audio is about here".
SemanticsNode markedParagraph(WidgetTester tester) {
  final nodes = markerNodes(tester);
  expect(nodes, hasLength(1));
  return nodes.single;
}

/// The "Estimated position" toggle's node.
SemanticsNode toggleNode(WidgetTester tester) =>
    tester.getSemantics(find.byKey(followIndicatorKey));

/// The labels of the two estimate actions, in the words of the spec.
const estimateActionLabels = [hearingThisLabel, listenFromHereLabel];
