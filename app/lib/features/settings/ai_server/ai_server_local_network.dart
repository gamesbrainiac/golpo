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

/// The host in the home network that [address] leads to, or null when it leads
/// elsewhere, to this device, or nowhere: an IP address, or a name that only
/// the home network knows. Such a name (`nas.local`, `nas`) is not looked up,
/// because on iOS the lookup itself brings up the question of the system.
Future<String?> homeHostOf(
  AiServerAddress address,
  HostResolver resolver,
) async {
  final host = address.host;
  if (address.isLiteral) {
    return _isAtHome(classifyAddressText(host)) ? host : null;
  }
  final name = host.toLowerCase();
  if (name == 'localhost' || name.endsWith('.localhost')) return null;
  if (name.endsWith('.local') || !name.contains('.')) return host;
  try {
    final found = await resolver.lookup(host).timeout(_lookupLimit);
    for (final each in found) {
      if (_isAtHome(classifyAddress(each))) return each.address;
    }
  } on Object {
    // The client looks it up again and says what is wrong.
  }
  return null;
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
      final host = await homeHostOf(address, resolver);
      return host == null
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
/// comes when the address [isNew].
Future<bool> askForLocalNetwork(
  BuildContext context,
  AiServerAddress address, {
  required bool isNew,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final access = container.read(localNetworkAccessProvider);
  final status = await access.status();
  final asks =
      status == LocalNetworkStatus.notAllowed ||
      status == LocalNetworkStatus.askedOnConnect && isNew;
  if (!asks) return true;
  final host = await homeHostOf(
    address,
    container.read(aiServerResolverProvider),
  );
  if (host == null) return true;
  if (!context.mounted || !await _explain(context)) return false;
  if (status == LocalNetworkStatus.notAllowed &&
      await access.request() == LocalNetworkStatus.notAllowed) {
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
      await homeHostOf(address, container.read(aiServerResolverProvider)) !=
          null,
    _ => false,
  };
}

Future<bool> _explain(BuildContext context) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => const _LocalNetworkSheet(),
    ) ??
    false;

class _LocalNetworkSheet extends StatelessWidget {
  const _LocalNetworkSheet();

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
          Text(aiLocalNetworkWhy(defaultTargetPlatform)),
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
