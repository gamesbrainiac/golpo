/// The plugin host's side of descriptor refresh (task 3.10 of
/// add-search-and-downloads; design D10): the core `DescriptorSource` over
/// [PluginGateway.getDownload].
///
/// The call passes no book id, so the gateway validates the descriptor and
/// stores nothing: a refresh may not change the content key (the core
/// refuses one that does), so the key the gateway stored at enqueue stays
/// the one in the vault. The plugin's message is never passed on; the core
/// sees only a [DescriptorFetchError].
library;

import 'package:golpo_core/golpo_core.dart';

import '../runtime/plugin_scheduler.dart';
import 'gateway_result.dart';
import 'plugin_gateway.dart';

/// The ONE table from a `getDownload` gateway failure to what a refresh
/// does. No default, so a new [GatewayErrorCode] fails to compile here.
///
/// - `auth-required`, `not-entitled`: their own needs-attention states.
/// - `network` with the host's reason `offline`: the device is offline.
/// - Worth calling again (the plugin's own network error, rate limit,
///   plugin faults including the deadline and crashes, unavailable,
///   cancelled): [DescriptorFetchError.transient].
/// - The plugin cannot be called, or the call was malformed:
///   [DescriptorFetchError.refused].
DescriptorFetchError descriptorFetchErrorFor(GatewayError error) =>
    switch (error.code) {
      GatewayErrorCode.authRequired => DescriptorFetchError.authRequired,
      GatewayErrorCode.notEntitled => DescriptorFetchError.notEntitled,
      GatewayErrorCode.network =>
        error.reason == 'offline'
            ? DescriptorFetchError.offline
            : DescriptorFetchError.transient,
      GatewayErrorCode.rateLimited ||
      GatewayErrorCode.pluginFault ||
      GatewayErrorCode.unavailable ||
      GatewayErrorCode.cancelled => DescriptorFetchError.transient,
      GatewayErrorCode.unsupported ||
      GatewayErrorCode.disabled ||
      GatewayErrorCode.suspended ||
      GatewayErrorCode.notInstalled ||
      GatewayErrorCode.invalidArgument ||
      GatewayErrorCode.damaged ||
      GatewayErrorCode.confirmationRefused => DescriptorFetchError.refused,
    };

/// Asks the entry's plugin for a fresh descriptor through the gateway.
final class GatewayDescriptorSource implements DescriptorSource {
  GatewayDescriptorSource(this._gateway);

  final PluginGateway _gateway;

  @override
  Future<DescriptorFetch> fetch(DownloadEntry entry, CancelToken cancel) async {
    final cancellation = CallCancellation();
    if (cancel.isCancelled) cancellation.cancel();
    cancel.onCancel(cancellation.cancel);
    final result = await _gateway.getDownload(
      entry.pluginId,
      entry.itemId,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess(:final value) => DescriptorFetched(value),
      GatewayFailure(:final error) => DescriptorFetchFailed(
        descriptorFetchErrorFor(error),
      ),
    };
  }
}
