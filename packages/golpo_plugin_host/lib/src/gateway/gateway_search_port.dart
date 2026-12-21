/// The plugin host's side of `PluginSearchSource` (task 1.5 of
/// add-search-and-downloads): the search port over [PluginGateway.search] and
/// the plugin-log writer of the source's own events.
library;

import 'package:golpo_core/golpo_core.dart';

import '../runtime/host_bridge.dart';
import '../runtime/plugin_scheduler.dart';
import 'gateway_arguments.dart';
import 'gateway_result.dart';
import 'plugin_gateway.dart';

/// The ONE table from a gateway failure to the section state of a source. The
/// switch has no default, so a new [GatewayErrorCode] fails to compile here.
///
/// - `auth-required` shows "Sign in to search".
/// - `rate-limited` (the plugin's, or the host's own back-off) shows the wait.
/// - `network` with reason `offline` is [SourceStatus.offline]; any other
///   network failure is a plain [SourceStatus.failed].
/// - `plugin-fault` reason `timeout` is [SourceStatus.timedOut]; reason
///   `invalid-output` (the answer was refused as a whole) is
///   [SourceStatus.invalidResponse]; other faults fail.
/// - Everything else (not entitled, unsupported, disabled, suspended, not
///   installed, cancelled, invalid argument, damaged, unavailable,
///   confirmation refused) is [SourceStatus.failed]: the plugin gave no
///   results and the section offers "Try again".
SourceStatus searchStatusForGatewayError(GatewayError error) =>
    switch (error.code) {
      GatewayErrorCode.authRequired => SourceStatus.needsSignIn,
      GatewayErrorCode.rateLimited => SourceStatus.rateLimited,
      GatewayErrorCode.network =>
        error.reason == 'offline' ? SourceStatus.offline : SourceStatus.failed,
      GatewayErrorCode.pluginFault => switch (error.reason) {
        'timeout' => SourceStatus.timedOut,
        'invalid-output' => SourceStatus.invalidResponse,
        _ => SourceStatus.failed,
      },
      GatewayErrorCode.notEntitled ||
      GatewayErrorCode.unsupported ||
      GatewayErrorCode.disabled ||
      GatewayErrorCode.suspended ||
      GatewayErrorCode.notInstalled ||
      GatewayErrorCode.cancelled ||
      GatewayErrorCode.invalidArgument ||
      GatewayErrorCode.damaged ||
      GatewayErrorCode.unavailable ||
      GatewayErrorCode.confirmationRefused => SourceStatus.failed,
    };

/// Calls `PluginGateway.search` for the first page or, with a token, a later
/// one (the gateway checks the token's size and characters). A cancelled token cancels
/// the gateway call, which aborts the plugin's pending host operations.
final class GatewaySearchPort implements PagedPluginSearchPort {
  GatewaySearchPort(this._gateway);

  final PluginGateway _gateway;

  @override
  Future<PluginSearchAnswer> search(
    String pluginId,
    String query,
    CancelToken cancel,
  ) => _call(pluginId, query, null, cancel);

  @override
  Future<PluginSearchAnswer> searchPage(
    String pluginId,
    String query,
    String page,
    CancelToken cancel,
  ) => _call(pluginId, query, page, cancel);

  Future<PluginSearchAnswer> _call(
    String pluginId,
    String query,
    String? page,
    CancelToken cancel,
  ) async {
    final cancellation = CallCancellation();
    if (cancel.isCancelled) cancellation.cancel();
    cancel.onCancel(cancellation.cancel);
    final result = await _gateway.search(
      pluginId,
      PluginSearchQuery(text: query),
      page: page,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess(:final value, :final issueCount) => PluginSearchPageAnswer(
        value,
        droppedCount: issueCount,
      ),
      GatewayFailure(:final error) => PluginSearchRefusal(
        searchStatusForGatewayError(error),
        retryAfterSeconds: error.retryAfterSeconds,
        reason: error.reason,
      ),
    };
  }
}

/// Calls `PluginGateway.searchTexts` (the `texts` capability) for the first
/// page or, with a token, a later one; failures map with the same table as
/// [GatewaySearchPort] ([searchStatusForGatewayError]). A cancelled token
/// cancels the gateway call.
final class GatewayTextSearchPort implements TextSearchPort {
  GatewayTextSearchPort(this._gateway);

  final PluginGateway _gateway;

  @override
  Future<TextSearchAnswer> searchTexts(
    String pluginId,
    String query,
    String? page,
    CancelToken cancel,
  ) async {
    final cancellation = CallCancellation();
    if (cancel.isCancelled) cancellation.cancel();
    cancel.onCancel(cancellation.cancel);
    final result = await _gateway.searchTexts(
      pluginId,
      PluginTextQuery(text: query),
      page: page,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess(:final value, :final issueCount) => TextSearchPageAnswer(
        value,
        droppedCount: issueCount,
      ),
      GatewayFailure(:final error) => TextSearchRefusal(
        searchStatusForGatewayError(error),
        retryAfterSeconds: error.retryAfterSeconds,
        reason: error.reason,
      ),
    };
  }
}

/// Writes the source's events to the plugin's own log as host entries.
final class PluginLogSearchLog implements PluginSearchLog {
  PluginLogSearchLog(this._sink, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final PluginLogSink _sink;
  final DateTime Function() _now;

  @override
  void add(
    String pluginId,
    PluginSearchLogLevel level,
    String message, {
    Map<String, int> counts = const {},
  }) => _sink.add(
    PluginLogEntry(
      pluginId: pluginId,
      time: _now(),
      level: switch (level) {
        PluginSearchLogLevel.info => PluginLogLevel.info,
        PluginSearchLogLevel.warn => PluginLogLevel.warn,
        PluginSearchLogLevel.error => PluginLogLevel.error,
      },
      message: message,
      fields: counts.isEmpty ? null : Map<String, Object?>.of(counts),
      entryPoint: 'search',
      fromHost: true,
    ),
  );
}
