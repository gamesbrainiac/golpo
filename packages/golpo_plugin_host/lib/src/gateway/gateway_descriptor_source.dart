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
  GatewayDescriptorSource(this._gateway, {this.hasAccount});

  final PluginGateway _gateway;

  /// Whether a plugin declares the `account` capability. Without it every
  /// plugin counts as having one (today's sign-in handling).
  final Future<bool> Function(String pluginId)? hasAccount;

  /// A failure of [error], carrying what the refresh needs to choose the
  /// "Plugin settings" fixes of a plugin without an account.
  Future<DescriptorFetchFailed> _failed(
    String pluginId,
    GatewayError error,
  ) async {
    var account = true;
    try {
      account = await hasAccount?.call(pluginId) ?? true;
    } on Object {
      account = true;
    }
    return DescriptorFetchFailed(
      descriptorFetchErrorFor(error),
      pluginHasAccount: account,
      pluginNetworkError: error.code == GatewayErrorCode.network,
    );
  }

  @override
  Future<DescriptorFetch> fetch(DownloadEntry entry, CancelToken cancel) async {
    final cancellation = CallCancellation();
    if (cancel.isCancelled) cancellation.cancel();
    cancel.onCancel(cancellation.cancel);
    if (entry.kind == DownloadKind.text) return _fetchText(entry, cancellation);
    final result = await _gateway.getDownload(
      entry.pluginId,
      entry.itemId,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess(:final value) => DescriptorFetched(value),
      GatewayFailure(:final error) => await _failed(entry.pluginId, error),
    };
  }

  /// A text entry asks `getTextDownload` in the format it was enqueued with
  /// (kept in its metadata); the answer is mapped with the size the search
  /// offered, so a refresh matches the stored file size.
  Future<DescriptorFetch> _fetchText(
    DownloadEntry entry,
    CallCancellation cancellation,
  ) async {
    final meta = TextDownloadMetadata.decode(entry.metadataJson);
    if (meta == null) {
      return const DescriptorFetchFailed(DescriptorFetchError.refused);
    }
    final result = await _gateway.getTextDownload(
      entry.pluginId,
      entry.itemId,
      meta.format,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess(:final value) => DescriptorFetched(
        textDescriptorToDownload(
          value,
          offeredSizeBytes: meta.offeredSizeBytes,
        ).markSecretBearingFiles(
          (url) => _gateway.urlCarriesSecret(entry.pluginId, url),
        ),
      ),
      GatewayFailure(:final error) => DescriptorFetchFailed(
        descriptorFetchErrorFor(error),
      ),
    };
  }
}

/// The first descriptor of a text the user chose: `getTextDownload` through
/// the gateway (HTTPS and the plugin's allowlist are checked by its
/// validator), mapped for the download manager.
final class GatewayTextDescriptorPort implements TextDescriptorPort {
  GatewayTextDescriptorPort(this._gateway);

  final PluginGateway _gateway;

  @override
  Future<StartDescriptorResult> fetch(
    TextDownloadChoice choice,
    CancelToken cancel,
  ) async {
    final cancellation = CallCancellation();
    if (cancel.isCancelled) cancellation.cancel();
    cancel.onCancel(cancellation.cancel);
    final result = await _gateway.getTextDownload(
      choice.pluginId,
      choice.itemId,
      choice.format,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess(:final value) => StartDescriptorFetched(
        textDescriptorToDownload(
          value,
          offeredSizeBytes: choice.offeredSizeBytes,
        ).markSecretBearingFiles(
          (url) => _gateway.urlCarriesSecret(choice.pluginId, url),
        ),
      ),
      GatewayFailure(:final error) => StartDescriptorFailed(
        error.code.wireName,
        reason: error.reason,
      ),
    };
  }
}
