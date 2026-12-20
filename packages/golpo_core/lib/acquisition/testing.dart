/// TEST SUPPORT ONLY. Fakes for the acquisition interfaces
/// (`import 'package:golpo_core/acquisition/testing.dart';`). Not exported
/// from `golpo_core.dart`; production code must not import it.
library;

import '../src/search/cancel_token.dart';
import 'acquisition_ports.dart';
import 'cost_authority.dart';

export 'in_memory_audit_store.dart';

/// A scripted [DetailsPort]: [handler] answers every fetch.
final class FakeDetailsPort implements DetailsPort {
  FakeDetailsPort(this.handler);

  FakeDetailsPort.returning(AcquisitionDetails details)
    : handler = ((_, _) async => details);

  FakeDetailsPort.failing(Object error)
    : handler = ((_, _) async => throw error);

  Future<AcquisitionDetails> Function(PluginTitle, CancelToken) handler;
  int calls = 0;
  final tokens = <CancelToken>[];

  @override
  Future<AcquisitionDetails> fetch(PluginTitle title, CancelToken cancel) {
    calls++;
    tokens.add(cancel);
    return handler(title, cancel);
  }
}

/// A scripted [AccountPort]; a successful refresh remembers the balance.
final class FakeAccountPort implements AccountPort {
  FakeAccountPort(this.handler, {this._known});

  FakeAccountPort.returning(AccountSnapshot snapshot, {this._known})
    : handler = ((_, _) async => snapshot);

  FakeAccountPort.failing(Object error, {this._known})
    : handler = ((_, _) async => throw error);

  Future<AccountSnapshot> Function(PluginTitle, CancelToken) handler;
  KnownBalance? _known;
  int calls = 0;
  final tokens = <CancelToken>[];

  @override
  Future<AccountSnapshot> refresh(PluginTitle title, CancelToken cancel) async {
    calls++;
    tokens.add(cancel);
    final snapshot = await handler(title, cancel);
    final balance = snapshot.account.balance;
    if (balance != null) {
      _known = KnownBalance(credits: balance, updatedAt: snapshot.updatedAt);
    }
    return snapshot;
  }

  @override
  KnownBalance? lastKnown(String pluginId) => _known;
}

/// A [LibraryLookup] over a set of source ids.
final class FakeLibraryLookup implements LibraryLookup {
  FakeLibraryLookup([Set<String>? sourceIds]) : sourceIds = sourceIds ?? {};

  final Set<String> sourceIds;

  @override
  Future<bool> contains(PluginTitle title) async =>
      sourceIds.contains(title.sourceId);
}

/// A [ConnectivityPort] a test flips.
final class FakeConnectivity implements ConnectivityPort {
  FakeConnectivity({this.isOnline = true});

  @override
  bool isOnline;
}
