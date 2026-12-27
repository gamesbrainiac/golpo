/// The plugin side of the book detail screen (task SRD-209): the core
/// acquisition ports over a running plugin host, plus the full validated
/// details the screen shows (the controller itself keeps only the facts the
/// cost authority needs).
///
/// Core never imports the plugin host, so every adapter lives here. Tests
/// replace the whole [PluginBookPorts] with a scripted one.
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Everything the acquisition controller of one app scope calls out to.
abstract interface class PluginBookPorts {
  DetailsPort get details;
  AccountPort get account;
  AcquirePort get acquire;
  EntitlementPort get entitlement;
  SignInPort get signIn;

  /// The host's counter of each plugin's versions and accounts.
  PluginGenerationPort get generations;

  /// The redaction the audit store is built with (the plugin log's one).
  AcquisitionTextRedactor get auditRedactor;

  /// The last full details fetched for [title], or null.
  PluginBookDetails? fullDetails(PluginTitle title);

  /// The plugin's network allowlist, or null when unknown. The sample
  /// preview checks the gateway-validated `sampleUrl` against it again.
  Future<DomainAllowlist?> allowlistOf(String pluginId);

  /// The sample at [url] as a temporary file, downloaded under the host's
  /// rules, or null when that was refused, failed or [cancelled]. For a
  /// plugin that may contact any website, whose samples are never streamed.
  Future<File?> downloadSample(
    String pluginId,
    Uri url,
    Future<void> cancelled,
  );
}

String _key(PluginTitle t) => '${t.pluginId}\u0000${t.sourceId}';

AcquisitionCallError _callError(GatewayError e) => AcquisitionCallError(
  e.code.wireName,
  reason: e.reason,
  retryAfterSeconds: e.retryAfterSeconds,
);

/// The ports over a started [PluginHost]: `getDetails`, `getAccount` (always
/// a forced read: a spend decision never uses a cached balance), `signIn`,
/// and `acquire` / `getDownload` through [GatewayAcquirePort].
final class HostPluginBookPorts implements PluginBookPorts {
  HostPluginBookPorts(this._host, SpendConfirmationIssuer issuer)
    : _acquirer = GatewayAcquirePort(
        _host.gateway,
        issuer,
        secrets: _host.secrets,
      );

  final PluginHost _host;
  final GatewayAcquirePort _acquirer;
  final _full = <String, PluginBookDetails>{};
  final _loading = <String, Future<PluginBookDetails>>{};
  final _known = <String, KnownBalance>{};

  @override
  late final DetailsPort details = _HostDetails(this);

  @override
  late final AccountPort account = _HostAccount(this);

  @override
  late final SignInPort signIn = _HostSignIn(_host);

  @override
  AcquirePort get acquire => _acquirer;

  @override
  PluginGenerationPort get generations => _acquirer;

  @override
  late final EntitlementPort entitlement = DescriptorRejectionOwnsTitle(
    _acquirer,
  );

  @override
  AcquisitionTextRedactor get auditRedactor => _acquirer.auditRedactor;

  @override
  PluginBookDetails? fullDetails(PluginTitle title) => _full[_key(title)];

  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async {
    try {
      final record = await _host.installed.byId(pluginId);
      return record == null
          ? null
          : DomainAllowlist.fromManifest(record.manifest);
    } on Object {
      return null;
    }
  }

  @override
  Future<File?> downloadSample(
    String pluginId,
    Uri url,
    Future<void> cancelled,
  ) => _host.downloadSample(pluginId, url, cancelled: cancelled);

  Future<PluginBookDetails> _fetch(PluginTitle title, CancelToken cancel) {
    final key = _key(title);
    final future = () async {
      final cancellation = CallCancellation();
      if (cancel.isCancelled) cancellation.cancel();
      cancel.onCancel(cancellation.cancel);
      final result = await _host.gateway.getDetails(
        title.pluginId,
        title.sourceId,
        cancellation: cancellation,
      );
      switch (result) {
        case GatewaySuccess(:final value):
          _full[key] = value;
          return value;
        case GatewayFailure(:final error):
          throw _callError(error);
      }
    }();
    _loading[key] = future;
    // A failure is the caller's to handle; this keeps the stored future from
    // reporting it a second time.
    future.then<void>((_) {}, onError: (Object _) {});
    return future;
  }

  Future<bool> _owned(PluginTitle title) async {
    final key = _key(title);
    try {
      final d = _full[key] ?? await _loading[key];
      return d?.item.availability is OwnedAvailability;
    } on Object {
      return false;
    }
  }
}

final class _HostDetails implements DetailsPort {
  _HostDetails(this._ports);
  final HostPluginBookPorts _ports;

  @override
  Future<AcquisitionDetails> fetch(
    PluginTitle title,
    CancelToken cancel,
  ) async => AcquisitionDetails.fromPlugin(await _ports._fetch(title, cancel));
}

final class _HostAccount implements AccountPort {
  _HostAccount(this._ports);
  final HostPluginBookPorts _ports;

  @override
  Future<AccountSnapshot> refresh(PluginTitle title, CancelToken cancel) async {
    final result = await _ports._host.accounts.refresh(
      title.pluginId,
      force: true,
    );
    switch (result) {
      case GatewayFailure(:final error):
        if (error.code == GatewayErrorCode.unsupported) {
          return AccountSnapshot(
            account: const AcquisitionAccount.none(),
            updatedAt: DateTime.now(),
          );
        }
        throw _callError(error);
      case GatewaySuccess(:final value):
        final at = value.updatedAt ?? DateTime.now();
        switch (value.state) {
          case PluginAccountState.signedIn:
            final balance = value.summary?.creditBalance;
            if (balance != null) {
              _ports._known[title.pluginId] = KnownBalance(
                credits: balance,
                updatedAt: at,
              );
            }
            return AccountSnapshot(
              account: AcquisitionAccount.signedIn(
                balance: balance,
                ownsTitle: await _ports._owned(title),
              ),
              updatedAt: at,
            );
          case PluginAccountState.signedOut || PluginAccountState.authRequired:
            return AccountSnapshot(
              account: const AcquisitionAccount.signedOut(),
              updatedAt: at,
            );
          case PluginAccountState.unknown:
            throw const AcquisitionCallError('unavailable');
        }
    }
  }

  @override
  KnownBalance? lastKnown(String pluginId) => _ports._known[pluginId];
}

final class _HostSignIn implements SignInPort {
  _HostSignIn(this._host);
  final PluginHost _host;

  @override
  Future<SignInResult> signIn(PluginTitle title) async {
    try {
      final result = await _host.accounts.signIn(title.pluginId);
      return switch (result) {
        GatewaySuccess(:final value) =>
          value.state == PluginAccountState.signedIn
              ? const SignInSucceeded()
              : const SignInFailed(),
        GatewayFailure(:final error) =>
          error.code == GatewayErrorCode.authRequired &&
                  error.reason == 'cancelled'
              ? const SignInCancelled()
              : const SignInFailed(),
      };
    } on Object {
      return const SignInFailed();
    }
  }
}

/// The ports while the plugin host is not running: every call fails as a
/// network failure (retryable), nothing is spent, nothing is sent.
final class UnavailablePluginBookPorts implements PluginBookPorts {
  UnavailablePluginBookPorts();

  final _redactor = SecretRedactor(InMemorySecretRegistry());

  @override
  DetailsPort get details => const _UnavailableDetails();
  @override
  AccountPort get account => const _UnavailableAccount();
  @override
  AcquirePort get acquire => const _UnavailableAcquire();
  @override
  EntitlementPort get entitlement => const _UnavailableAcquire();
  @override
  SignInPort get signIn => const _UnavailableSignIn();
  @override
  PluginGenerationPort get generations => const _UnavailableGenerations();
  @override
  AcquisitionTextRedactor get auditRedactor => _redactor.redactText;
  @override
  PluginBookDetails? fullDetails(PluginTitle title) => null;
  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async => null;
  @override
  Future<File?> downloadSample(
    String pluginId,
    Uri url,
    Future<void> cancelled,
  ) async => null;
}

final class _UnavailableDetails implements DetailsPort {
  const _UnavailableDetails();
  @override
  Future<AcquisitionDetails> fetch(PluginTitle title, CancelToken cancel) =>
      Future.error(const AcquisitionCallError('network'));
}

final class _UnavailableAccount implements AccountPort {
  const _UnavailableAccount();
  @override
  Future<AccountSnapshot> refresh(PluginTitle title, CancelToken cancel) =>
      Future.error(const AcquisitionCallError('network'));
  @override
  KnownBalance? lastKnown(String pluginId) => null;
}

final class _UnavailableAcquire implements AcquirePort, EntitlementPort {
  const _UnavailableAcquire();
  @override
  Future<AcquireAnswer> acquire(
    PluginTitle title,
    int credits,
    ApprovalRedeemed approval,
  ) async => const AcquireNotSent('unavailable');
  @override
  Future<EntitlementAnswer> verify(
    PluginTitle title,
    CancelToken cancel,
  ) async => const EntitlementUnknown('network');
}

final class _UnavailableSignIn implements SignInPort {
  const _UnavailableSignIn();
  @override
  Future<SignInResult> signIn(PluginTitle title) async => const SignInFailed();
}

final class _UnavailableGenerations implements PluginGenerationPort {
  const _UnavailableGenerations();
  @override
  PluginGeneration generationOf(String pluginId) =>
      const PluginGeneration(0, PluginGenerationCause.availability);
  @override
  Stream<String> get generationChanges => const Stream.empty();
}

/// The entitlement probe as the download step needs it (task 3.37): a
/// `getDownload` that answered with a descriptor the host's contract check
/// refused (`plugin-fault`, reason `invalid-descriptor` or
/// `unsupported-cipher`) still means the account owns the title. It counts
/// as verified, so the download step runs, asks again, refuses the same
/// descriptor and shows the rejection sentence attributed to the plugin,
/// instead of "unverified". Every other answer is passed on.
final class DescriptorRejectionOwnsTitle implements EntitlementPort {
  const DescriptorRejectionOwnsTitle(this._inner);

  final EntitlementPort _inner;

  @override
  Future<EntitlementAnswer> verify(
    PluginTitle title,
    CancelToken cancel,
  ) async {
    final answer = await _inner.verify(title, cancel);
    if (answer is EntitlementUnknown &&
        isDescriptorRejection(answer.code, answer.reason)) {
      return const EntitlementVerified();
    }
    return answer;
  }
}
