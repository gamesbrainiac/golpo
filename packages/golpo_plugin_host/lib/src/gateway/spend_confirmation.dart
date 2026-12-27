/// The host-only proof that the user agreed to spend credits (task 4.6 of
/// add-plugin-runtime; design D8; plugin-host-api spec, "Host-confirmed
/// acquisition").
///
/// `PluginGateway.acquire` takes a [SpendConfirmation] and nothing else can
/// stand in for one:
///
/// - The class is `final` and its only constructor is private to this
///   library, so no other library can construct, extend, implement or mix
///   it in. It has no `copyWith`, no JSON form and no `const` constructor.
/// - The only code in this library that calls the constructor is the two
///   mints of [SpendConfirmationIssuer]:
///   - [SpendConfirmationIssuer.issueAfterUserConfirmed], whose only caller
///     is the app's confirmation controller
///     (`app/lib/features/plugins/confirm/`), after the user tapped the
///     confirm button of the host's own sheet;
///   - [SpendConfirmationIssuer.issueForRedeemedApproval] (design D6 of
///     add-search-and-downloads, task SRD-206), whose only caller is
///     `GatewayAcquirePort`: it mints the confirmation from the core
///     acquisition controller's [ApprovalRedeemed], which exists only after
///     the user confirmed that controller's host sheet and the controller
///     redeemed the approval for this one call. The confirmation then
///     carries the approval's own token, binding and expiry, so the
///     approval the user gave and the confirmation the gateway checks are
///     one and the same spend.
///   These facts are checked by source-scanning tests
///   (`app/test/features/plugins/confirm/`).
/// - What it binds comes from a [SpendOffer], which is built only from a
///   validated `getDetails` result ([SpendOffer.fromDetails]): the plugin,
///   the book id, the title and the exact credit cost. The method is always
///   `credit`, the only valid one.
/// - It carries a random single-use token (128 bits from `Random.secure`,
///   base64url) that the gateway passes to the plugin as
///   `acquire(id, 'credit', { confirmationToken })`, an idempotency key the
///   plugin can forward to its store. The token is not secret from the
///   plugin, but it cannot be guessed in advance; it is never logged and
///   [SpendConfirmation.toString] leaves it out.
/// - It is consumed by the first [SpendConfirmation.redeemForAcquire],
///   synchronously and whatever the outcome, so two concurrent `acquire`
///   calls with the same confirmation make at most one plugin call, and a
///   failed or timed-out call cannot be retried with it: the app shows the
///   sheet again and gets a new confirmation with a new token.
/// - It expires [spendConfirmationLifetime] after the tap, and is void as
///   soon as the plugin is updated or its account changes
///   ([SpendConfirmation.pluginGeneration]).
///
/// What Dart cannot guarantee: any code in this library could call the
/// private constructor (the scanning test pins the one call site); any host
/// code can call the public issuer (the scanning test pins the one caller);
/// host code can still bypass the gateway by asking `PluginScheduler.call`
/// for the `acquire` entry point directly (a separate scanning test,
/// `test/gateway/acquire_call_sites_test.dart`, pins the one place that
/// names it); and `dart:mirrors`, where it
/// exists (not in Flutter), ignores privacy. These are properties of the
/// host's own code, kept by review and those tests, not a sandbox boundary.
library;

import 'dart:convert';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';

/// What the user is asked to confirm, taken from a validated `getDetails`
/// result, never from free text.
final class SpendOffer {
  SpendOffer._({
    required this.pluginId,
    required this.bookId,
    required this.title,
    required this.credits,
    required this.pluginGeneration,
  });

  /// The offer for [details] from [pluginId], or null when the title is not
  /// offered for credits: its availability is not `{ credits }` (owned and
  /// free titles need no spend), or `acquireMethods` does not list `credit`.
  ///
  /// [pluginGeneration] is the plugin's generation number before the details
  /// were asked for.
  static SpendOffer? fromDetails(
    String pluginId,
    PluginBookDetails details, {
    required int pluginGeneration,
  }) {
    final availability = details.item.availability;
    if (availability is! CreditAvailability) return null;
    if (!details.acquireMethods.contains(AcquireMethod.credit)) return null;
    // The contract keeps 1..maxCredits; checked again so no zero or
    // negative "spend" can ever be confirmed.
    if (availability.credits < 1 ||
        availability.credits > ContractLimits.maxCredits) {
      return null;
    }
    return SpendOffer._(
      pluginId: pluginId,
      bookId: details.id,
      title: details.item.title,
      credits: availability.credits,
      pluginGeneration: pluginGeneration,
    );
  }

  final String pluginId;

  /// The plugin's id of the title (what `acquire` receives).
  final String bookId;

  /// The title as the plugin's details named it (plain, sanitised text).
  final String title;

  /// The exact cost, 1..`ContractLimits.maxCredits`.
  final int credits;

  /// The plugin's generation the details belong to.
  final int pluginGeneration;

  @override
  String toString() => 'SpendOffer($pluginId, $bookId, $credits credit(s))';
}

/// Why [SpendConfirmation.redeemForAcquire] refused.
enum SpendRefusal {
  /// The confirmation was already presented to an `acquire` (whatever came
  /// of it).
  spent('spent'),

  /// More than [spendConfirmationLifetime] passed since the tap, or the
  /// clock is before the tap.
  expired('expired'),

  /// It confirms a spend through another plugin.
  otherPlugin('other-plugin'),

  /// It confirms a spend on another title.
  otherBook('other-book');

  const SpendRefusal(this.wireName);

  final String wireName;
}

/// The outcome of [SpendConfirmation.redeemForAcquire].
sealed class SpendRedemption {
  const SpendRedemption();
}

/// The confirmation covers the call; [token] goes to the plugin.
final class SpendRedeemed extends SpendRedemption {
  const SpendRedeemed(this.token);

  final String token;

  @override
  String toString() => 'SpendRedeemed';
}

/// The confirmation does not cover the call; the plugin must not be called.
final class SpendRefused extends SpendRedemption {
  const SpendRefused(this.refusal);

  final SpendRefusal refusal;

  @override
  String toString() => 'SpendRefused(${refusal.wireName})';
}

/// Mints [SpendConfirmation]s and remembers every redeemed token. The app
/// holds one for its lifetime.
final class SpendConfirmationIssuer {
  /// [now] is the clock for issuing and expiry (injected in tests).
  SpendConfirmationIssuer({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Random _random = Random.secure();
  final Set<String> _redeemed = {};

  /// Mints the confirmation for [offer]. Call it only from the confirmation
  /// controller, after the user tapped the confirm button of the host's
  /// sheet showing [offer]; a test fails on any other call site.
  SpendConfirmation issueAfterUserConfirmed(SpendOffer offer) {
    final issuedAt = _now();
    return SpendConfirmation._(
      this,
      _newToken(),
      pluginId: offer.pluginId,
      bookId: offer.bookId,
      title: offer.title,
      credits: offer.credits,
      pluginGeneration: offer.pluginGeneration,
      issuedAt: issuedAt,
      expiresAt: issuedAt.add(spendConfirmationLifetime),
    );
  }

  /// Mints the confirmation for [approval], which the core acquisition
  /// controller handed out after the user confirmed its host sheet and has
  /// just redeemed for one `acquire` call. Call it only from
  /// `GatewayAcquirePort`, right before `PluginGateway.acquire`; a test
  /// fails on any other call site.
  ///
  /// Returns null, and the approval is spent, when it was presented before
  /// ([ApprovalRedeemed.claim]), whatever issuer saw it, or when its
  /// lifetime is longer than [spendConfirmationLifetime] or its cost is
  /// outside 1..`ContractLimits.maxCredits`. The confirmation carries the
  /// approval's token, plugin, title, cost, confirm time and expiry
  /// unchanged; [SpendConfirmation.redeemForAcquire] then refuses it for
  /// another plugin or title, after the expiry, or once its token was
  /// redeemed by this issuer.
  SpendConfirmation? issueForRedeemedApproval(ApprovalRedeemed approval) {
    if (!approval.claim()) return null;
    final lifetime = approval.expiresAt.difference(approval.issuedAt);
    if (lifetime > spendConfirmationLifetime || lifetime <= Duration.zero) {
      return null;
    }
    if (approval.credits < 1 || approval.credits > ContractLimits.maxCredits) {
      return null;
    }
    return SpendConfirmation._(
      this,
      approval.token,
      pluginId: approval.pluginId,
      bookId: approval.sourceId,
      title: approval.title,
      credits: approval.credits,
      pluginGeneration: approval.pluginGeneration,
      issuedAt: approval.issuedAt,
      expiresAt: approval.expiresAt,
    );
  }

  String _newToken() {
    final bytes = [
      for (var i = 0; i < spendConfirmationTokenBytes; i++)
        _random.nextInt(256), // not-a-limit: the range of a byte
    ];
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}

/// The user's confirmed agreement to spend [credits] credits on [bookId]
/// through [pluginId], usable for one `acquire` call. See the library
/// comment for who can make one.
final class SpendConfirmation {
  SpendConfirmation._(
    this._issuer,
    this._token, {
    required this.pluginId,
    required this.bookId,
    required this.title,
    required this.credits,
    required this.pluginGeneration,
    required this.issuedAt,
    required this.expiresAt,
  });

  final SpendConfirmationIssuer _issuer;
  final String _token;
  bool _spent = false;

  final String pluginId;
  final String bookId;

  /// The title the user saw.
  final String title;

  /// The cost the user saw and agreed to.
  final int credits;

  /// The generation of the plugin (its version and account, see
  /// `PluginScheduler.generationOf`) the sheet's facts were read from; the
  /// gateway refuses the spend in any other.
  final int pluginGeneration;

  /// When the user tapped confirm.
  final DateTime issuedAt;

  /// The first instant at which it is no longer redeemable.
  final DateTime expiresAt;

  /// Always [AcquireMethod.credit]: the only method `acquire` accepts.
  AcquireMethod get method => AcquireMethod.credit;

  /// Whether it was presented to an `acquire` already.
  bool get isSpent => _spent;

  /// Consumes the confirmation and says whether it covers an `acquire` of
  /// [bookId] through [pluginId] now. Only `PluginGateway.acquire` calls it
  /// (a test fails on any other call site).
  ///
  /// It is spent by the first call whatever the answer (a confirmation
  /// presented for the wrong plugin or book, or too late, is void), and the
  /// check and the marking happen in one synchronous step, so of two
  /// concurrent callers only the first can get [SpendRedeemed].
  SpendRedemption redeemForAcquire({
    required String pluginId,
    required String bookId,
  }) {
    if (_spent || !_issuer._redeemed.add(_token)) {
      _spent = true;
      return const SpendRefused(SpendRefusal.spent);
    }
    _spent = true;
    final now = _issuer._now();
    if (now.isBefore(issuedAt) || !now.isBefore(expiresAt)) {
      return const SpendRefused(SpendRefusal.expired);
    }
    if (pluginId != this.pluginId) {
      return const SpendRefused(SpendRefusal.otherPlugin);
    }
    if (bookId != this.bookId) {
      return const SpendRefused(SpendRefusal.otherBook);
    }
    return SpendRedeemed(_token);
  }

  /// Never shows the token.
  @override
  String toString() =>
      'SpendConfirmation($pluginId, $bookId, $credits credit(s)'
      '${_spent ? ', spent' : ''})';
}
