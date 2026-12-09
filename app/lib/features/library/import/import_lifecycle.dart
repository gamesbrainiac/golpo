import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where app lifecycle changes come from. A seam so widget tests can send the
/// app to the background and bring it back without the platform.
abstract interface class AppLifecycleSource {
  /// The state right now, or null before the engine has reported one.
  AppLifecycleState? get current;

  /// Every later change.
  Stream<AppLifecycleState> get changes;
}

/// The [AppLifecycleSource] of the running app: [WidgetsBinding].
class BindingLifecycleSource
    with WidgetsBindingObserver
    implements AppLifecycleSource {
  BindingLifecycleSource() {
    WidgetsBinding.instance.addObserver(this);
  }

  final _changes = StreamController<AppLifecycleState>.broadcast(sync: true);

  @override
  AppLifecycleState? get current => WidgetsBinding.instance.lifecycleState;

  @override
  Stream<AppLifecycleState> get changes => _changes.stream;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _changes.add(state);

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_changes.close());
  }
}

/// The lifecycle source; tests override it.
final appLifecycleSourceProvider = Provider<AppLifecycleSource>((ref) {
  final source = BindingLifecycleSource();
  ref.onDispose(source.dispose);
  return source;
});

/// Whether [state] means the app is in the background. `inactive` is
/// transient (a system dialog, the app switcher opening) and does not count.
bool isAway(AppLifecycleState state) =>
    state == AppLifecycleState.paused ||
    state == AppLifecycleState.hidden ||
    state == AppLifecycleState.detached;

/// The app's lifecycle state, `resumed` until the platform says otherwise.
class AppLifecycleNotifier extends Notifier<AppLifecycleState> {
  @override
  AppLifecycleState build() {
    final source = ref.watch(appLifecycleSourceProvider);
    final sub = source.changes.listen((s) => state = s);
    ref.onDispose(sub.cancel);
    return source.current ?? AppLifecycleState.resumed;
  }
}

final appLifecycleProvider =
    NotifierProvider<AppLifecycleNotifier, AppLifecycleState>(
      AppLifecycleNotifier.new,
    );
