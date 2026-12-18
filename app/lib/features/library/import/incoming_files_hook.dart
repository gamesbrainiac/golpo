import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/platform/incoming_files/incoming_files.dart';
import 'package:golpo/platform/incoming_files/incoming_files_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Imports the files other apps share with Golpo or open with it (task 2.13).
///
/// The files the app was started with are taken after the first frame, never
/// before it, and the ones that arrive later are imported as they come, on
/// whatever screen is showing: the tab and the route are not touched. The
/// copy runs through the add-books flow ([ImportFlowController.startIncoming])
/// so progress, duplicates and the summary behave as for a picked file.
class IncomingFilesHook extends ConsumerStatefulWidget {
  const IncomingFilesHook({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<IncomingFilesHook> createState() => _IncomingFilesHookState();
}

class _IncomingFilesHookState extends ConsumerState<IncomingFilesHook> {
  StreamSubscription<List<IncomingFile>>? _arrivals;

  @override
  void initState() {
    super.initState();
    final port = ref.read(incomingFilesProvider);
    _arrivals = port.arrivals.listen(_import);
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _import(await port.takeInitial());
    });
  }

  void _import(List<IncomingFile> files) {
    if (!mounted || files.isEmpty) return;
    unawaited(ref.read(importFlowProvider.notifier).startIncoming(files));
  }

  @override
  void dispose() {
    unawaited(_arrivals?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
