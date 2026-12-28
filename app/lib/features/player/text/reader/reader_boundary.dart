import 'dart:async';

import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo/features/player/text/reader/reader_states.dart';
import 'package:material_ui/material_ui.dart';

// The error boundary of the Text slot (add-companion-texts task 2.16, design
// D15: "reader isolated from the audio isolate and wrapped in an error
// boundary").
//
// What it is, honestly. Flutter has no try/catch for a subtree, so two
// layers work together:
//
// 1. Every entry point of the reader returns a state instead of throwing
//    (`ReaderHost` turns an opener that throws, hangs or answers garbage
//    into the failure state; the position saver and the link launcher are
//    wrapped where they are called). This is the layer that matters.
// 2. [ReaderErrorBoundary] is the last resort for an exception thrown while
//    BUILDING something under it. Flutter catches such an exception in the
//    throwing element and builds `ErrorWidget.builder`'s widget in its
//    place; [installReaderErrorHook] makes that builder return a [_Trip]
//    when a boundary is above, which tells the boundary, which swaps its
//    whole subtree for the failure view (Retry and Unlink).
//
// What it cannot contain: an exception thrown while LAYING OUT or PAINTING a
// render object (Flutter reports it and the object draws nothing; the
// boundary is not told), and an error in a callback or future that no reader
// code awaits or guards (it reaches the zone's error handler like any other
// app error). None of these can reach the audio handler: it is not called
// from the reader, and the reader holds no reference to it.

/// The widget [installReaderErrorHook] swaps in for a throwing build.
class _Trip extends StatefulWidget {
  const _Trip(this.details, this.previous);

  final FlutterErrorDetails details;
  final ErrorWidgetBuilder previous;

  @override
  State<_Trip> createState() => _TripState();
}

class _TripState extends State<_Trip> {
  _BoundaryState? _boundary;

  @override
  void initState() {
    super.initState();
    _boundary = context.findAncestorStateOfType<_BoundaryState>();
    final boundary = _boundary;
    if (boundary != null) {
      scheduleMicrotask(() => boundary._tripped(widget.details));
    }
  }

  @override
  Widget build(BuildContext context) => _boundary == null
      ? widget.previous(widget.details)
      : const SizedBox.shrink();
}

ErrorWidgetBuilder? _installed;

/// Makes a build error under a [ReaderErrorBoundary] trip that boundary
/// instead of showing Flutter's error widget. Idempotent; builds outside any
/// boundary look as before. Called once at startup (and by tests in
/// `setUpAll`: Flutter's test binding rejects a builder changed mid-test).
void installReaderErrorHook() {
  if (_installed != null) return;
  final previous = ErrorWidget.builder;
  ErrorWidget.builder = _installed = (details) => _Trip(details, previous);
}

/// Shows [child]; when something under it throws while building, shows the
/// failure state with [onUnlink] and a Retry that builds [child] afresh.
class ReaderErrorBoundary extends StatefulWidget {
  const ReaderErrorBoundary({
    super.key,
    required this.child,
    required this.onUnlink,
  });

  final Widget child;
  final VoidCallback? onUnlink;

  @override
  State<ReaderErrorBoundary> createState() => _BoundaryState();
}

class _BoundaryState extends State<ReaderErrorBoundary> {
  bool _failed = false;
  int _generation = 0;

  void _tripped(FlutterErrorDetails details) {
    if (!mounted || _failed) return;
    // The type only: the message may quote the book.
    logCompanionTextProblem('The reader crashed', details.exception);
    setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return SafeArea(
        child: ReaderStateView(
          state: const ReaderFailed(),
          onRetry: () => setState(() {
            _failed = false;
            _generation++;
          }),
          onUnlink: widget.onUnlink,
        ),
      );
    }
    return KeyedSubtree(key: ValueKey(_generation), child: widget.child);
  }
}
