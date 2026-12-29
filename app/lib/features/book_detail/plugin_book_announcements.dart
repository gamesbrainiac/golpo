/// What the plugin book detail screen says to a screen reader, and when
/// (spec "Detail screen accessibility and layout": state changes are
/// announced politely, without moving focus). One policy per screen:
///
/// * the details loaded (once per screen);
/// * a state that explains a problem or a wait (failure, offline, not found,
///   unverified, uncertain, refused, pending, still waiting, sign-in needed,
///   a notice such as "You are offline"), once each time it appears;
/// * a spend that completed: the title is now the user's.
///
/// The sample control announces "Sample unavailable" itself, and the added
/// download is announced with [announceDownloadAdded] by whatever enqueues it.
/// Nothing is said for loading or the working states in between, and nothing
/// is repeated while the same state is rebuilt or re-emitted. Live regions are
/// not used: they would speak again on every rebuild.
library;

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:golpo/features/book_detail/plugin_book_text.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo_core/golpo_core.dart';

/// Politely says "Added to downloads" (the focus stays where it is). The
/// download hand-off calls it once the title is in the queue.
void announceDownloadAdded(BuildContext context) =>
    announceToScreenReader(context, PluginBookText.addedToDownloads);

class PluginBookAnnouncementPolicy {
  bool _loadedSaid = false;
  bool _spent = false;
  String? _last;

  /// What [state] adds to what was said, or null.
  String? update(AcquisitionState state, {required String pluginName}) {
    if (state is AcquisitionAcquiring || state is AcquisitionVerifying) {
      _spent = true;
    }
    final key = _keyOf(state);
    if (key == _last) return null;
    // A silent state resets the memory: the same problem after "Try again"
    // is news again.
    _last = key;
    if (key == null) return null;
    final wait = pluginBookWait(state);
    final said = _say(state, pluginName);
    // The wait is said once, with the problem it belongs to; it is not a
    // countdown, so nothing is said again as it runs down.
    return wait == null || said == null
        ? said
        : '$said. ${SearchStrings.tryAgainIn(wait)}';
  }

  String? _say(AcquisitionState state, String pluginName) {
    return switch (state) {
      AcquisitionReady() => _ready(state),
      AcquisitionEntitled() => _entitled(),
      AcquisitionFailed() || AcquisitionOffline() => PluginBookText.failure(
        pluginName,
        state.message ?? '',
      ),
      AcquisitionDownload(outcome: DownloadDescriptorRejected()) =>
        PluginBookText.failure(pluginName, state.message),
      _ => state.message,
    };
  }

  String? _ready(AcquisitionReady s) {
    final lines = [if (!_loadedSaid) PluginBookText.detailsLoaded, ?s.message];
    _loadedSaid = true;
    return lines.isEmpty ? null : lines.join('. ');
  }

  String _entitled() {
    final spent = _spent;
    _spent = false;
    _loadedSaid = true;
    return spent
        ? PluginBookText.spendCompleted
        : PluginBookText.entitledMessage;
  }

  /// The identity of what the state says; null for a state that says nothing.
  String? _keyOf(AcquisitionState s) => switch (s) {
    AcquisitionLoading() ||
    AcquisitionCheckingCost() ||
    AcquisitionConfirming() ||
    AcquisitionConfirmed() ||
    AcquisitionAcquiring() ||
    AcquisitionVerifying() => null,
    // "Added to downloads" is announced by whatever enqueued it.
    AcquisitionDownload(outcome: DownloadStarted()) => null,
    _ => '${s.name}:${s.message}',
  };
}
