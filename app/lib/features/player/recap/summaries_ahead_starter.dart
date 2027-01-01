/// Runs [SummariesAhead] in the app while "Prepare while charging" is on
/// (add-book-summaries task 4.2).
///
/// It works only while the app is alive: on Android until the system freezes or
/// ends the process, on iOS while Golpo is on the screen or plays. Nothing is
/// scheduled with the system, so nothing runs once the app is closed. While
/// the switch is off, nothing is read but the switch.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_summaries_visibility.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/quiet_work/quiet_work_conditions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// How often is looked whether there is something to do. Neither system is
/// asked to tell when a charger is plugged in.
const summariesAheadInterval = Duration(minutes: 5);

/// See the library comment.
class SummariesAheadStarter extends ConsumerStatefulWidget {
  const SummariesAheadStarter({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SummariesAheadStarter> createState() =>
      _SummariesAheadStarterState();
}

class _SummariesAheadStarterState extends ConsumerState<SummariesAheadStarter> {
  late final ProviderContainer _container;
  _Runner? _runner;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    if (!_container.read(aiSummariesShownProvider)) return;
    ref.listenManual(aiAheadProvider, (_, next) {
      final isOn = next.value ?? false;
      if (isOn) {
        (_runner ??= _Runner(_container)).start();
      } else {
        _runner?.stop();
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _runner?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// [SummariesAhead] and what wakes it.
class _Runner {
  _Runner(this._container);

  final ProviderContainer _container;

  late final _ahead = SummariesAhead(
    service: () => _container.read(summaryServiceProvider.future),
    heardText: (bookId) async =>
        (await _container.read(heardTextProvider.future))(bookId),
    books: () async =>
        startedBooks(await _container.read(libraryDatabaseProvider.future)),
    mayWork: _mayWork,
    isUserWaiting: () =>
        _container.read(recapJobsProvider).values.any((w) => w is RecapRunning),
    clock: _container.read(playbackClockProvider),
    watchText: _watchText,
    // The tab shows it when it is open.
    onMade: (bookId) => _container.invalidate(recapProvider(bookId)),
  );

  Timer? _tick;

  /// What wakes it; kept when it is switched off, for the request that is
  /// still running.
  List<void Function()>? _ends;

  void start() {
    _ends ??= _listen();
    _tick ??= _container
        .read(playbackClockProvider)
        .scheduleRepeating(summariesAheadInterval, _look);
    unawaited(_ahead.switchOn());
  }

  void stop() {
    _tick?.cancel();
    _tick = null;
    _ahead.switchOff();
  }

  void close() {
    stop();
    for (final end in _ends ?? const <void Function()>[]) {
      end();
    }
    _ends = null;
    _ahead.close();
  }

  void _look() => unawaited(_ahead.look());

  List<void Function()> _listen() {
    // Not `ref.listen`: that rests while nobody looks.
    final server = _container.listen(summaryModelProvider, (before, now) {
      // Every change of the server gives a new model.
      if (now != null) unawaited(_ahead.startAfresh());
    });
    final jobs = _container.listen(recapJobsProvider, (before, now) {
      for (final MapEntry(key: (bookId, subject), :value) in now.entries) {
        // Names wait for a request that is running: most often it is the
        // chapter they need.
        if (subject != null &&
            value is RecapRunning &&
            before?[(bookId, subject)] is! RecapRunning) {
          _ahead.makeWayFor(bookId, subject);
        }
      }
      if (!now.values.any((w) => w is RecapRunning)) _look();
    });
    final network = _container
        .read(platformConnectivityProvider)
        .kindChanges
        .listen((_) => _look());
    // The user may have corrected the chapters of the text meanwhile.
    final life = AppLifecycleListener(
      onHide: _ahead.leave,
      onResume: () => unawaited(_ahead.comeBack()),
    );
    // The media notification can start the app without a screen.
    if (WidgetsBinding.instance.lifecycleState
        case AppLifecycleState.hidden ||
            AppLifecycleState.paused ||
            AppLifecycleState.detached) {
      _ahead.leave();
    }
    return [
      server.close,
      jobs.close,
      () => unawaited(network.cancel()),
      life.dispose,
    ];
  }

  /// The switch of the very source that would be asked; a server that text may
  /// be sent to while nobody looks on, a model and the consent; the charger and
  /// the network; and no question of the system, which would come out of
  /// nowhere.
  Future<bool> _mayWork() async {
    try {
      final setup = await _container.read(aiServerProvider.future);
      final address = setup.address;
      // Read anew: another source may have been chosen a moment ago, and its
      // switch is its own.
      final record = await _container.read(aiServerRecordProvider.future);
      final list = await record.read();
      final now = list?[list.inUse];
      return now != null &&
          now.isPreparing &&
          now.id == setup.inUse?.id &&
          setup.model != null &&
          address != null &&
          mayPrepareAhead(address) &&
          await _container.read(quietWorkConditionsProvider).areMet() &&
          await _container
              .read(aiServerProvider.notifier)
              .canConnectWithoutQuestion();
    } on Object {
      // The secure storage is locked.
      return false;
    }
  }

  void Function() _watchText(
    String bookId,
    String textId,
    void Function() gone,
  ) => _container.listen(recapTextIdProvider(bookId), (_, next) {
    if (next.hasValue && next.value != textId) gone();
  }, fireImmediately: true).close;
}
