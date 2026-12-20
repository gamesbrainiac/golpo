/// The narrow port `PluginSearchSource` calls plugins through.
library;

import '../plugins/contracts/contracts.dart';
import 'cancel_token.dart';
import 'source_state.dart';

/// How one plugin `search` call ended. The plugin host adapter (over
/// `PluginGateway.search`) produces it; the gateway has already validated the
/// answer with `validateSearchResult`, which drops invalid items and price
/// items, collapses repeated ids and stops at its own item limit.
sealed class PluginSearchAnswer {
  const PluginSearchAnswer();
}

/// The plugin answered with a validated page.
final class PluginSearchPageAnswer extends PluginSearchAnswer {
  const PluginSearchPageAnswer(this.page, {this.droppedCount = 0});

  final PluginSearchPage page;

  /// How many items or fields the validator dropped or cut from the raw
  /// answer (the gateway's issue count).
  final int droppedCount;
}

/// The call produced no page; [status] is the section state to show.
final class PluginSearchRefusal extends PluginSearchAnswer {
  const PluginSearchRefusal(this.status, {this.retryAfterSeconds, this.reason});

  /// One of the problem states (`failed`, `rateLimited`, `needsSignIn`,
  /// `offline`, `timedOut`, `invalidResponse`).
  final SourceStatus status;

  /// The plugin's wait hint for `rateLimited`; null when it gave none.
  final int? retryAfterSeconds;

  /// The host's reason code (never plugin text), for diagnostics.
  final String? reason;
}

/// Calls the `search` entry point of a plugin. Never throws for an expected
/// failure; cancelling [cancel] aborts the plugin call.
abstract interface class PluginSearchPort {
  Future<PluginSearchAnswer> search(
    String pluginId,
    String query,
    CancelToken cancel,
  );
}

/// A port that can also load later pages. Kept apart from [PluginSearchPort]
/// so existing ports need no change.
abstract interface class PagedPluginSearchPort implements PluginSearchPort {
  /// Calls `search` with the plugin's own [page] token (never altered).
  Future<PluginSearchAnswer> searchPage(
    String pluginId,
    String query,
    String page,
    CancelToken cancel,
  );
}

/// How serious a [PluginSearchLog] entry is.
enum PluginSearchLogLevel { info, warn, error }

/// Where the source writes to a plugin's own log. Entries carry fixed
/// wording and counts only: never query text, item text or secrets.
abstract interface class PluginSearchLog {
  void add(
    String pluginId,
    PluginSearchLogLevel level,
    String message, {
    Map<String, int> counts,
  });
}
