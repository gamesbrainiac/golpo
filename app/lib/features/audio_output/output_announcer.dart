import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// Tells a screen reader where audio moves to ("Playing on headphones")
/// whenever the output route changes while a book is loaded (spec "Picker
/// accessibility": output changes are announced). One instance, above the
/// mini player in the shell, so the picker, the player and the lock-screen
/// route changes are all covered once. Nothing is said before a book is
/// loaded, and nothing touches the platform until then: the route source is
/// subscribed lazily by its first listener.
class OutputChangeAnnouncer extends ConsumerStatefulWidget {
  const OutputChangeAnnouncer({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OutputChangeAnnouncer> createState() =>
      _OutputChangeAnnouncerState();
}

class _OutputChangeAnnouncerState extends ConsumerState<OutputChangeAnnouncer> {
  StreamSubscription<OutputRoute>? _subscription;
  OutputRoute? _last;

  @override
  void initState() {
    super.initState();
    _subscription = ref
        .read(outputRouteSourceProvider)
        ?.changes
        .listen(_changed);
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  void _changed(OutputRoute route) {
    if (route == _last) return;
    _last = route;
    if (!ref.read(playbackEngineProvider.exists)) return;
    if (ref.read(playbackStateProvider).value?.bookId == null) return;
    announceToScreenReader(context, outputAnnouncement(route));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
