/// The fix actions of a Needs attention row (task 3.20 of
/// add-search-and-downloads; design D10, spec "Needs attention fixes").
///
/// Which button a row gets comes from the core's fix identifier on the entry
/// (`DownloadManager.signInFix`, `DownloadManager.retryFix`), never from a
/// list of the app's own; the two codes whose fix is not a core identifier
/// are named here: storage codes offer "Manage storage" and `not-entitled`
/// offers only "Remove". Every row can also be removed.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/downloads/download_control.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// The buttons a needs-attention row can offer.
enum AttentionFix {
  signIn('sign-in'),
  manageStorage('storage'),
  retry('retry'),
  tryAgain('try-again'),
  pluginSettings('plugin-settings'),
  remove('remove');

  const AttentionFix(this.keyName);

  /// The action part of the button's [downloadControlKey].
  final String keyName;
}

/// Codes of entries that stopped for lack of space (the library's own
/// "no room" at hand-off, fix `free-space`, among them).
const _storageCodes = {'low-storage', 'storage-full', handoffStorageFullCode};

/// The code that gets no retry: the account does not own the title.
const _notEntitled = 'not-entitled';

/// The buttons of [item], the fix first and "Remove" last. A fix the app does
/// not know (or none) leaves "Remove" alone.
List<AttentionFix> attentionFixesFor(DownloadItem item) {
  final code = item.entry.stateReason ?? item.errorCode;
  if (code == _notEntitled) return const [AttentionFix.remove];
  if (_storageCodes.contains(code)) {
    return const [AttentionFix.manageStorage, AttentionFix.remove];
  }
  return switch (item.entry.attentionFix) {
    DownloadManager.signInFix => const [
      AttentionFix.signIn,
      AttentionFix.remove,
    ],
    DownloadManager.retryFix => const [AttentionFix.retry, AttentionFix.remove],
    // A plugin without an account (add-librivox-debrid): its own settings.
    PluginSettingsAttentionFix.settingsOnly => const [
      AttentionFix.pluginSettings,
      AttentionFix.remove,
    ],
    PluginSettingsAttentionFix.retryAndSettings => const [
      AttentionFix.tryAgain,
      AttentionFix.pluginSettings,
      AttentionFix.remove,
    ],
    _ => const [AttentionFix.remove],
  };
}

/// Plugins whose sign-in the Downloads tab's own "Sign in" button is running
/// (it resumes their entries itself, to say how many resumed), so the
/// automatic resume leaves them to it.
final downloadsTabSignInsProvider = Provider<Set<String>>((ref) => <String>{});

/// Starts the plugin's own sign-in (the account orchestration the plugin
/// detail screen and the Search tab use) and says whether it ended signed
/// in. A cancel, a failure or no host answers false and changes nothing.
final downloadsSignInProvider = Provider<Future<bool> Function(String)>((ref) {
  return (pluginId) async {
    final launcher = ref.read(pluginAccountLauncherProvider);
    if (launcher == null) return false;
    final port = ref.read(pluginHostPortProvider);
    final before = await port.account(pluginId);
    await launcher.signIn(pluginId);
    final after = await port.account(pluginId);
    return after.state == PluginAccountState.signedIn ||
        (after != before && after.state == PluginAccountState.unknown);
  };
});

/// Where "Manage storage" goes: the library storage view, the same place the
/// Downloads footer's "Manage downloaded books" link opens.
final downloadsManageStorageProvider = Provider<void Function(BuildContext)>(
  (ref) =>
      (context) => context.go(AppRoutes.libraryStorage),
);

/// The fix buttons of one needs-attention row.
class AttentionControls extends ConsumerWidget {
  const AttentionControls({
    required this.item,
    required this.title,
    required this.controller,
    this.onRowGone,
    super.key,
  });

  final DownloadItem item;

  /// The title as drawn (clipped), named in every spoken label.
  final String title;

  final DownloadsController controller;

  /// Called after an action that takes rows out of this section, so the
  /// screen can put focus somewhere sensible.
  final VoidCallback? onRowGone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = item.id;
    final pluginId = item.entry.pluginId;
    final signIn = ref.read(downloadsSignInProvider);
    final manageStorage = ref.read(downloadsManageStorageProvider);

    Widget button(
      AttentionFix fix,
      String text,
      String label,
      Future<void> Function() run,
    ) => DownloadControl(
      key: downloadControlKey(id, fix.keyName),
      text: text,
      label: label,
      onPressed: run,
    );

    Future<void> doSignIn() async {
      final say = announcerFor(context);
      // The automatic resume on any sign-in leaves this one to the button,
      // which says how many resumed.
      final running = ref.read(downloadsTabSignInsProvider)..add(pluginId);
      try {
        if (!await signIn(pluginId)) return;
        final resumed = await controller.resumeAfterSignIn(pluginId);
        say(DownloadsText.resumedAfterSignIn(resumed));
        if (resumed > 0) onRowGone?.call();
      } finally {
        running.remove(pluginId);
      }
    }

    Future<void> doRemove() async {
      final say = announcerFor(context);
      if (!await _confirmRemove(context, title)) return;
      await controller.cancel(id);
      say(DownloadsText.removed(title));
      onRowGone?.call();
    }

    return Wrap(
      spacing: 4,
      children: [
        for (final fix in attentionFixesFor(item))
          switch (fix) {
            AttentionFix.signIn => button(
              fix,
              DownloadsText.signIn,
              DownloadsText.signInLabel(title),
              doSignIn,
            ),
            AttentionFix.manageStorage => button(
              fix,
              StorageShortfall.action,
              DownloadsText.manageStorageLabel(title),
              () async => manageStorage(context),
            ),
            AttentionFix.retry => button(
              fix,
              DownloadsText.retry,
              DownloadsText.label(DownloadsText.retry, title),
              () => controller.retry(id),
            ),
            AttentionFix.tryAgain => button(
              fix,
              PluginSettingsFixStrings.tryAgain,
              DownloadsText.label(PluginSettingsFixStrings.tryAgain, title),
              () => controller.retry(id),
            ),
            AttentionFix.pluginSettings => button(
              fix,
              PluginSettingsFixStrings.pluginSettings,
              DownloadsText.label(
                PluginSettingsFixStrings.pluginSettings,
                title,
              ),
              () async =>
                  unawaited(context.push(pluginDetailLocation(pluginId))),
            ),
            AttentionFix.remove => button(
              fix,
              DownloadsText.remove,
              DownloadsText.label(DownloadsText.remove, title),
              doRemove,
            ),
          },
      ],
    );
  }
}

/// Asks before a remove deletes anything, naming the title. Keeping the entry
/// is the default: it has the focus, and dismissing the dialog keeps it too.
Future<bool> _confirmRemove(BuildContext context, String title) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(DownloadsText.removeTitle(title)),
      content: const Text(DownloadsText.removeBody),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(
            minimumSize: const Size(downloadTarget, downloadTarget),
          ),
          child: const Text(DownloadsText.keepEntry),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(
            minimumSize: const Size(downloadTarget, downloadTarget),
          ),
          child: const Text(DownloadsText.remove),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
