/// The plugin runtime lifecycle (plugin-sandbox spec, "Deterministic
/// lifecycle"): exactly these six states and the transitions below.
library;

/// State of one plugin's runtime slot.
enum PluginRuntimeState {
  /// No worker and no QuickJS runtime. Initial state, and the state after a
  /// failed load, an unload (idle or LRU, task 2.9), a runtime-killing fault
  /// or a resume from [suspended]. `load` leaves it.
  unloaded,

  /// A worker isolate is reading, hashing and evaluating the bundle and
  /// checking entry points.
  loading,

  /// Loaded and idle: calls may start.
  ready,

  /// A call is running in the runtime.
  busy,

  /// Taken out of service (5 faults in 10 minutes, task 2.8, or a credit
  /// anomaly, design D16): no worker, no calls are routed, `load` is
  /// refused. Left only by `resume` (the user re-enables the plugin) or by
  /// disposal; an app restart starts with a fresh, unloaded runtime.
  suspended,

  /// Terminal: the runtime and its worker are gone for good.
  disposed;

  /// The states this state may move to.
  Set<PluginRuntimeState> get next => _transitions[this]!;

  /// Whether moving from this state to [to] is allowed.
  bool canMoveTo(PluginRuntimeState to) => next.contains(to);
}

const _transitions = <PluginRuntimeState, Set<PluginRuntimeState>>{
  // load
  PluginRuntimeState.unloaded: {
    PluginRuntimeState.loading,
    PluginRuntimeState.suspended,
    PluginRuntimeState.disposed,
  },
  // load succeeded / failed (or the worker died)
  PluginRuntimeState.loading: {
    PluginRuntimeState.ready,
    PluginRuntimeState.unloaded,
    PluginRuntimeState.disposed,
  },
  // call starts / unload or worker died / suspend
  PluginRuntimeState.ready: {
    PluginRuntimeState.busy,
    PluginRuntimeState.unloaded,
    PluginRuntimeState.suspended,
    PluginRuntimeState.disposed,
  },
  // call ended / call ended with a runtime-killing fault or the worker died
  PluginRuntimeState.busy: {
    PluginRuntimeState.ready,
    PluginRuntimeState.unloaded,
    PluginRuntimeState.disposed,
  },
  // resume
  PluginRuntimeState.suspended: {
    PluginRuntimeState.unloaded,
    PluginRuntimeState.disposed,
  },
  PluginRuntimeState.disposed: {},
};
