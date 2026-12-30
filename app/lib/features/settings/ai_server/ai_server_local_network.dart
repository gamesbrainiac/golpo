/// The permission of the system to reach the user's AI server in the home
/// network (add-book-summaries task 2.3): Golpo explains it before the system
/// asks, and tells a refusal from a server that cannot be found where the
/// system allows it.
///
/// It decides only what to say and when to ask. Which address may be connected
/// to is the rule of the client (design D2), which stays as it is.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/platform/local_network/local_network_access.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/net_io.dart';
import 'package:material_ui/material_ui.dart';

const aiLocalNetworkSheetKey = ValueKey('ai-local-network-sheet');
const aiLocalNetworkGoKey = ValueKey('ai-local-network-go');
const aiLocalNetworkNotNowKey = ValueKey('ai-local-network-not-now');

/// What the system says about the home network. Overridden in tests.
final localNetworkAccessProvider = Provider<LocalNetworkAccess>(
  (ref) => ChannelLocalNetworkAccess(),
);

/// Looks up the names of servers here. Overridden in tests.
final aiServerResolverProvider = Provider<HostResolver>(
  (ref) => const SystemHostResolver(),
);

const _lookupLimit = Duration(seconds: 5);

/// Where an address leads, as far as it can be known without connecting.
typedef HomeHost = ({
  /// Whether it leads into the home network, or may do so because its name
  /// could not be looked up.
  bool maybeHome,

  /// What to connect to there: a private IP address, or a `.local` name. Null
  /// when it leads elsewhere, to this device, or was not found.
  String? host,
});

/// Where [address] leads. Every name is looked up, and only a private address
/// is handed on, so that nothing is connected to outside the home network. The
/// exception is a `.local` name, which only the home network answers: on iOS
/// the lookup itself brings up the question of the system.
Future<HomeHost> homeHostOf(
  AiServerAddress address,
  HostResolver resolver,
) async {
  const elsewhere = (maybeHome: false, host: null);
  final host = address.host;
  if (address.isLiteral) {
    return _isAtHome(classifyAddressText(host))
        ? (maybeHome: true, host: host)
        : elsewhere;
  }
  final name = host.toLowerCase();
  if (name == 'localhost' || name.endsWith('.localhost')) return elsewhere;
  if (name.endsWith('.local')) return (maybeHome: true, host: host);
  try {
    final found = await resolver.lookup(host).timeout(_lookupLimit);
    for (final each in found) {
      if (_isAtHome(classifyAddress(each))) {
        return (maybeHome: true, host: each.address);
      }
    }
    if (found.isNotEmpty) return elsewhere;
  } on Object {
    // The client looks it up again and says what is wrong.
  }
  return (maybeHome: true, host: null);
}

bool _isAtHome(AddressCategory category) =>
    category == AddressCategory.private ||
    category == AddressCategory.linkLocal;

/// Whether [failure] is what a refusal of the system looks like: Android lets
/// the connection run into the time limit, iOS has no route or no such name.
bool mayBeLocalNetwork(AiServerFailure failure) => switch (failure) {
  AiServerFailure.cannotConnect ||
  AiServerFailure.notFound ||
  AiServerFailure.timeout => true,
  _ => false,
};

/// Runs [ask], a request to [address]. When it fails because the system keeps
/// Golpo from the home network, the error is
/// [AiServerFailure.localNetworkRefused].
///
/// With [retry] a request that failed only because iOS was still asking is
/// made once more after the user has allowed it. [cancel] ends the wait.
Future<T> withLocalNetworkReason<T>(
  AiServerAddress address,
  Future<T> Function() ask, {
  required LocalNetworkAccess access,
  required HostResolver resolver,
  required CancelToken cancel,
  bool retry = false,
}) async {
  try {
    return await ask();
  } on AiServerException catch (error) {
    if (!mayBeLocalNetwork(error.failure) || cancel.isCancelled) rethrow;
    final stopped = Completer<LocalNetworkVerdict>();
    cancel.onCancel(() {
      if (!stopped.isCompleted) stopped.complete(LocalNetworkVerdict.unknown);
    });
    Future<LocalNetworkVerdict> find() async {
      final (maybeHome: _, :host) = await homeHostOf(address, resolver);
      // Stopping ends the waiting below, not this: nothing is connected to
      // for a server that was removed or changed during the lookup.
      return host == null || cancel.isCancelled
          ? LocalNetworkVerdict.unknown
          : access.afterFailure(host, address.base.port);
    }

    final verdict = await Future.any([find(), stopped.future]);
    if (cancel.isCancelled) {
      throw const AiServerException(AiServerFailure.cancelled);
    }
    if (verdict == LocalNetworkVerdict.refused) {
      throw const AiServerException(AiServerFailure.localNetworkRefused);
    }
    // After a time limit the server was reached and is slow: once is enough.
    if (retry &&
        verdict == LocalNetworkVerdict.reached &&
        error.failure != AiServerFailure.timeout) {
      return ask();
    }
    rethrow;
  }
}

/// Explains why the system asks about the home network, before it does, and
/// lets Android ask. False when the user does not want it now; nothing may be
/// connected to then. Fails with [AiServerFailure.localNetworkRefused] when
/// Android does not give the permission.
///
/// iOS does not say whether it has asked already, so there the explanation
/// comes when the address [isNew], and also when its name was not found just
/// now: the client looks it up again, and may then reach the home network.
/// Android asks only when `request` is called, so there it can wait.
///
/// Fails with [AiServerFailure.cancelled] once [cancel] is cancelled. False,
/// without a question, when one is needed while [canAsk] says no.
Future<bool> askForLocalNetwork(
  BuildContext context,
  AiServerAddress address, {
  required bool isNew,
  CancelToken? cancel,
  bool Function()? canAsk,
}) async {
  void checkStopped() {
    if (cancel?.isCancelled ?? false) {
      throw const AiServerException(AiServerFailure.cancelled);
    }
  }

  final container = ProviderScope.containerOf(context, listen: false);
  final access = container.read(localNetworkAccessProvider);
  final status = await access.status();
  final asks =
      status == LocalNetworkStatus.notAllowed ||
      status == LocalNetworkStatus.askedOnConnect && isNew;
  if (!asks) return true;
  final (:maybeHome, :host) = await homeHostOf(
    address,
    container.read(aiServerResolverProvider),
  );
  checkStopped();
  final onAndroid = status == LocalNetworkStatus.notAllowed;
  if (!maybeHome || onAndroid && host == null) return true;
  if (!(canAsk?.call() ?? true) ||
      !context.mounted ||
      !await _explain(context, isSure: host != null)) {
    return false;
  }
  checkStopped();
  if (onAndroid && await access.request() == LocalNetworkStatus.notAllowed) {
    throw const AiServerException(AiServerFailure.localNetworkRefused);
  }
  return true;
}

/// Whether [failure] at [address] may be a refusal that the system does not
/// report, so that the user has to look in the settings.
Future<bool> mayHideRefusal(
  ProviderContainer container,
  AiServerAddress address,
  AiServerFailure failure,
) async {
  if (!mayBeLocalNetwork(failure)) return false;
  return switch (await container.read(localNetworkAccessProvider).status()) {
    LocalNetworkStatus.askedOnConnect || LocalNetworkStatus.unknown =>
      (await homeHostOf(
            address,
            container.read(aiServerResolverProvider),
          )).host !=
          null,
    _ => false,
  };
}

Future<bool> _explain(BuildContext context, {required bool isSure}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => _LocalNetworkSheet(isSure: isSure),
    ) ??
    false;

class _LocalNetworkSheet extends StatelessWidget {
  const _LocalNetworkSheet({required this.isSure});

  /// Whether the server is known to be in the home network.
  final bool isSure;

  @override
  Widget build(BuildContext context) {
    const minimum = Size(120, 48);
    return SingleChildScrollView(
      key: aiLocalNetworkSheetKey,
      padding: const EdgeInsets.fromLTRB(
        GolpoSpacing.xl,
        0,
        GolpoSpacing.xl,
        GolpoSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              aiLocalNetworkTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: GolpoSpacing.md),
          Text(aiLocalNetworkWhy(defaultTargetPlatform, isSure: isSure)),
          const SizedBox(height: GolpoSpacing.md),
          const Text(aiLocalNetworkLimits),
          const SizedBox(height: GolpoSpacing.xl),
          Wrap(
            spacing: GolpoSpacing.md,
            runSpacing: GolpoSpacing.sm,
            children: [
              FilledButton(
                key: aiLocalNetworkGoKey,
                style: FilledButton.styleFrom(minimumSize: minimum),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(aiLocalNetworkGo),
              ),
              TextButton(
                key: aiLocalNetworkNotNowKey,
                style: TextButton.styleFrom(minimumSize: minimum),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(aiLocalNetworkNotNow),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
