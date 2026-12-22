/// The credit spend of the book detail screen (task SRD-210): the real
/// [PluginBookActions].
///
/// The only way from a tap on "Use N credits" to a plugin `acquire` call:
///
/// 1. `AcquisitionController.tapPrimaryAction` refreshes stale facts and
///    opens the confirming state (or refuses: offline, cost no longer
///    available, signed out).
/// 2. The host's [showSpendConfirmationSheet] shows the controller's own
///    [ConfirmationSheet]; Cancel, dismiss, back and leaving the screen end
///    in `cancelConfirmation` (a `cancelled` audit row, nothing sent).
/// 3. Only a tap on Confirm calls `AcquisitionController.confirm`, the one
///    producer of a `SpendApproval` (null: double tap, offline, stale facts).
///    Stale facts show the sheet again, with the refreshed cost, to confirm
///    again.
/// 4. `AcquisitionController.acquire` redeems the approval (single use, 60 s)
///    and calls the plugin once. This code never calls it again: a failure
///    ends in a state that offers "Try again", which starts at step 1.
/// 5. A verified title hands over to [PluginBookActions.startDownload].
///
/// There is no setting, flag or remembered choice anywhere on this path
/// (`test/features/book_detail/confirm_flow_test.dart` scans for one).
library;

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/book_detail/plugin_book_announcements.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo_core/golpo_core.dart';

/// The production [PluginBookActions]: the spend is real and a title that
/// is the user's is enqueued through the controller's download step (task
/// SRD-214; a no-op while [downloadStartWiringProvider] is unwired). Opening
/// a library book is still a no-op.
class HostPluginBookActions implements PluginBookActions {
  HostPluginBookActions({
    this.armDelay = spendConfirmArmDelay,
    this.trustOf = _unverified,
    this.libraryBookOf = _noBook,
  });

  /// The library book id of a plugin title (its recorded source), or null.
  final Future<String?> Function(PluginTitle title) libraryBookOf;

  static Future<String?> _noBook(PluginTitle _) async => null;

  /// The host's trust level of the installed plugin [pluginId]; unknown
  /// plugins count as unverified.
  final Future<PluginTrust> Function(String pluginId) trustOf;

  static Future<PluginTrust> _unverified(String _) async =>
      PluginTrust.unverified;

  /// How long Confirm stays disabled after the sheet opens.
  final Duration armDelay;

  /// Controllers with a spend flow running: a second tap while one runs
  /// (the button is still on screen behind the sheet's barrier) does nothing.
  final _running = Set<AcquisitionController>.identity();

  @override
  Future<void> spendCredits(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {
    final controller = t.controller;
    if (!_running.add(controller)) return;
    try {
      final gate = await controller.tapPrimaryAction();
      if (!context.mounted) {
        await controller.cancelConfirmation();
        return;
      }
      await _flow(context, t, gate);
    } finally {
      _running.remove(controller);
    }
  }

  @override
  Future<void> resumeConfirmation(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {
    final controller = t.controller;
    if (controller.state is! AcquisitionConfirming) return;
    if (!_running.add(controller)) return;
    try {
      await _flow(context, t, ActionGate.confirm);
    } finally {
      _running.remove(controller);
    }
  }

  @override
  Future<void> startDownload(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {
    final controller = t.controller;
    await controller.startDownload();
    if (!context.mounted) return;
    _announceIfAdded(context, controller.state);
  }

  /// "Added to downloads", once, when the enqueue succeeded.
  void _announceIfAdded(BuildContext context, AcquisitionState state) {
    if (state is AcquisitionDownload && state.outcome is DownloadStarted) {
      announceDownloadAdded(context);
    }
  }

  /// Opens the title's library book (`/library/book/:id`, route
  /// `libraryBook`); nothing when it is not in the library (yet).
  @override
  Future<void> openInLibrary(
    BuildContext context,
    PluginBookActionTarget t,
  ) async {
    String? id;
    try {
      id = await libraryBookOf(t.title);
    } on Object {
      id = null;
    }
    if (id == null || !context.mounted) return;
    await context.pushNamed(libraryBookRouteName, pathParameters: {'id': id});
  }

  Future<void> _flow(
    BuildContext context,
    PluginBookActionTarget t,
    ActionGate first,
  ) async {
    final controller = t.controller;
    var gate = first;
    while (gate == ActionGate.confirm) {
      final state = controller.state;
      if (state is! AcquisitionConfirming) return;
      if (!context.mounted) {
        await controller.cancelConfirmation();
        return;
      }
      PluginTrust trust;
      try {
        trust = await trustOf(t.title.pluginId);
      } on Object {
        trust = PluginTrust.unverified;
      }
      if (!context.mounted || controller.state is! AcquisitionConfirming) {
        await controller.cancelConfirmation();
        return;
      }
      final confirmed = await showSpendConfirmationSheet(
        context,
        sheet: state.sheet,
        trust: trust,
        states: controller.changes,
        armDelay: armDelay,
      );
      if (!confirmed) {
        await controller.cancelConfirmation();
        return;
      }
      final approval = await controller.confirm();
      if (approval == null) {
        // Nothing was spent. If the facts were stale the controller has
        // fetched them again and asks again, with the refreshed cost.
        gate = controller.state is AcquisitionConfirming
            ? ActionGate.confirm
            : ActionGate.unavailable;
        continue;
      }
      final after = await controller.acquire(approval);
      if (!context.mounted) return;
      // With the download step wired the controller has enqueued already.
      _announceIfAdded(context, after);
      if (after is AcquisitionEntitled) {
        await startDownload(
          context,
          PluginBookActionTarget(
            controller: controller,
            title: t.title,
            action: const DownloadOwnedAction(),
          ),
        );
      }
      return;
    }
  }
}
