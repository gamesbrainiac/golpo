import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:golpo_core/golpo_core.dart';

/// Speaks [message] through the screen reader, politely (after what it is
/// reading). For state changes that the focused control does not already
/// read, such as the chapter after "Next chapter" or the speed after a pick.
void announceToScreenReader(BuildContext context, String message) =>
    announcerFor(context)(message);

/// A function that announces like [announceToScreenReader] but no longer
/// needs [context], for a caller whose widget is gone before it speaks (a
/// sheet that closes on a pick).
void Function(String message) announcerFor(BuildContext context) {
  final view = View.of(context);
  final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
  return (message) =>
      unawaited(SemanticsService.sendAnnouncement(view, message, direction));
}

/// "Chapter 3 of 12, The Arrival": the chapter [state] is in, or null for a
/// book without chapters.
String? chapterAnnouncement(PlaybackState state) {
  final title = state.chapterTitle;
  if (title == null) return null;
  return 'Chapter ${(state.chapterIndex ?? 0) + 1} of ${state.chapterCount}, '
      '$title';
}

/// Runs a chapter [jump] the user asked for (next, previous or a pick in the
/// list) and then announces the chapter the engine ended up in, because the
/// control the user used does not say it.
Future<void> jumpAndAnnounce(
  BuildContext context,
  PlaybackEngine engine,
  Future<void> Function() jump,
) async {
  await jump();
  if (!context.mounted) return;
  final text = chapterAnnouncement(engine.state);
  if (text != null) announceToScreenReader(context, text);
}
