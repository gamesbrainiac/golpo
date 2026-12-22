/// A [TextFollowController] with the reader and the matches faked, for the
/// follow scenarios of the `chapter-matching` domain features (TXT-310).
library;

import 'package:golpo_core/golpo_core.dart';

import '../steps/registry.dart' show ScenarioContext;

/// Audio chapter i is matched to text chapter i for i below [unmatchedAudio];
/// [unmatchedAudio] itself (the "opening credits") has no match.
const int unmatchedAudio = 12;

/// The matches the follow scenarios use.
final FollowMatches followScenarioMatches = FollowMatches([
  for (var i = 0; i < unmatchedAudio; i++) i,
  null,
]);

/// The follow controller, its issued jumps and a mark to tell new ones.
final class FollowRig {
  /// Creates a rig on book `book-follow` with the scenario matches, Text tab
  /// closed.
  FollowRig() {
    controller
      ..bookChanged('book-follow')
      ..matchesChanged(followScenarioMatches);
    controller.commands.listen(jumps.add);
  }

  static const _key = 'follow.rig';

  /// The state machine under test.
  final TextFollowController controller = TextFollowController();

  /// Every jump the controller asked for.
  final List<FollowJump> jumps = [];

  /// Jumps issued before the step under test.
  int mark = 0;

  /// The rig of this scenario, or null.
  static FollowRig? maybeOf(ScenarioContext ctx) =>
      ctx.state[_key] as FollowRig?;

  /// The rig of this scenario, created on first use.
  static FollowRig of(ScenarioContext ctx) =>
      (ctx.state[_key] ??= FollowRig()) as FollowRig;

  /// Remembers how many jumps exist now.
  void markNow() => mark = jumps.length;

  /// Jumps issued since [markNow].
  List<FollowJump> get fresh => jumps.sublist(mark);

  /// Audio chapter [audio] is playing and the Text tab opened and settled.
  void openAt(int audio) {
    controller.audioChapterChanged(audio);
    controller.textOpened();
    settle();
  }

  /// Tells the controller the last jump finished.
  void settle() {
    if (jumps.isNotEmpty) controller.jumpSettled(jumps.last.id);
  }
}
