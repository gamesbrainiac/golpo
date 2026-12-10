import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// The app's one [SpendConfirmationIssuer]: it remembers every redeemed
/// token for the life of the process.
final spendConfirmationIssuerProvider = Provider<SpendConfirmationIssuer>(
  (ref) => SpendConfirmationIssuer(),
);

/// The confirmation controller over the app's issuer.
final spendConfirmationControllerProvider =
    Provider<SpendConfirmationController>(
      (ref) => SpendConfirmationController(
        ref.watch(spendConfirmationIssuerProvider),
      ),
    );

/// The only way the app obtains a [SpendConfirmation] (design D8; task 4.6).
///
/// [confirm] shows the host's [SpendConfirmationSheet] for an offer and
/// mints a confirmation only when the user tapped its confirm button. The
/// caller passes the result straight to `PluginGateway.acquire`, which
/// consumes it. Flow for the screens of later tasks:
///
/// 1. `getDetails` → `SpendOffer.fromDetails` (null: nothing to spend).
/// 2. `confirm(...)` → null means the user said no: do not call anything.
/// 3. `gateway.acquire(pluginId, offer.bookId, 'credit', confirmation)`.
/// 4. On any failure, "Try again" starts again at step 2: the old
///    confirmation is spent and the gateway refuses it ("Retry requires a
///    fresh confirmation"). After a `network` failure or a timeout the spend
///    may still have happened at the store, so the screen refreshes the
///    account (`getAccount`) before offering to try again.
class SpendConfirmationController {
  SpendConfirmationController(
    this._issuer, {
    this.armDelay = spendConfirmArmDelay,
  });

  final SpendConfirmationIssuer _issuer;

  /// How long the confirm button stays disabled after the sheet opens.
  final Duration armDelay;

  bool _showing = false;

  /// Whether a confirmation sheet is open now.
  bool get isShowing => _showing;

  /// Asks the user to confirm [offer] from [pluginName] (with its
  /// [trustLabel] and the account's [creditBalance] when known).
  ///
  /// Returns the confirmation only after a tap on the confirm button; null
  /// for Cancel, a barrier tap, back, a swipe down, the app going to the
  /// background, or when a sheet is already open (a second tap on whatever
  /// opened it does not stack a second sheet).
  Future<SpendConfirmation?> confirm(
    BuildContext context, {
    required SpendOffer offer,
    required String pluginName,
    String? trustLabel,
    int? creditBalance,
  }) async {
    if (_showing) return null;
    _showing = true;
    var confirmed = false;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => SpendConfirmationSheet(
          offer: offer,
          pluginName: pluginName,
          trustLabel: trustLabel,
          creditBalance: creditBalance,
          armDelay: armDelay,
          onConfirm: () => confirmed = true,
        ),
      );
    } finally {
      _showing = false;
    }
    if (!confirmed) return null;
    // The user tapped confirm on the sheet that showed exactly this offer.
    return _issuer.issueAfterUserConfirmed(offer);
  }
}
