/// The cost authority: the single place that decides what a title costs and
/// which primary action the detail screen offers (task SRD-203).
///
/// Pure Dart over values, no I/O. Rules, all from the book-acquisition spec:
///
/// * Cost and method come from the item's DETAILS only. The search badge is
///   accepted solely to detect a contradiction; it never feeds a cost.
/// * `credit` and `free` are the only acquire methods. Any other method (a
///   money purchase, a subscription, an external link, a made-up kind) is
///   ignored and never surfaced, not even by name.
/// * A credit cost must be an integer in `1..`[ContractLimits.maxCredits]. A
///   missing, zero, negative, fractional or absurd cost makes the details
///   invalid: the action is [UnavailableAction], never "free".
/// * A price or currency in details is dropped: no output field carries one.
/// * Several valid methods: library and ownership first (nothing is spent),
///   then `free`, then `credit`. There is one credit cost per title, so no
///   "lowest cost" choice exists; if two costs were ever offered the lowest
///   would be taken, and an invalid one still invalidates the details.
///
/// Open choices, taken on the safe side (never spend or show more than the
/// user expects): an unknown balance offers no spend; an unknown library
/// membership (failed lookup, SRD-205) offers no spend; invalid credit details
/// make a title unavailable even when `free` is also listed; ownership and
/// library membership still win over invalid details because they spend
/// nothing.
library;

import '../src/plugins/contracts/book_details.dart';
import '../src/plugins/contracts/book_item.dart';
import '../src/plugins/contracts/contract_limits.dart';
import '../src/search/search_badge.dart';

/// The details of one title as the plugin returned them, reduced to the
/// facts the cost authority may use. Build it from a validated
/// `PluginBookDetails` with [AcquisitionDetails.fromPlugin], or feed the raw
/// values directly (the raw form lets the authority defend itself even when
/// an earlier validator is changed or bypassed).
final class AcquisitionDetails {
  const AcquisitionDetails({
    this.title,
    this.methods = const [],
    this.credits,
    this.hasPrice = false,
    this.coverUrl,
  });

  /// Reads the facts from validated details: the declared methods and the
  /// item's credit availability as the cost.
  factory AcquisitionDetails.fromPlugin(PluginBookDetails d) =>
      AcquisitionDetails(
        title: d.item.title,
        methods: [for (final m in d.acquireMethods) m.wireName],
        credits: switch (d.item.availability) {
          CreditAvailability(:final credits) => credits,
          _ => null,
        },
        coverUrl: d.item.coverUrl,
      );

  /// The title as the validated details name it (plain text), shown on the
  /// host confirmation; null when only the raw facts were given.
  final String? title;

  /// Acquire method names as declared. Unknown names are ignored.
  final List<String> methods;

  /// The declared credit cost, as the plugin sent it (any number type; null
  /// when absent).
  final Object? credits;

  /// True when the plugin supplied a price or currency. The value itself is
  /// never kept.
  final bool hasPrice;

  /// The plugin's cover address, when the details have one (the download
  /// carries it to the hand-off).
  final Uri? coverUrl;
}

/// The facts about the plugin account.
final class AcquisitionAccount {
  const AcquisitionAccount._({
    required this.hasAccount,
    required this.signedIn,
    required this.balance,
    required this.ownsTitle,
  });

  /// A plugin without the account capability: nothing can be spent.
  const AcquisitionAccount.none()
    : this._(
        hasAccount: false,
        signedIn: false,
        balance: null,
        ownsTitle: false,
      );

  /// A signed-out account.
  const AcquisitionAccount.signedOut()
    : this._(
        hasAccount: true,
        signedIn: false,
        balance: null,
        ownsTitle: false,
      );

  /// A signed-in account. A null [balance] means unknown (not yet loaded or
  /// the refresh failed); [ownsTitle] says the account reports the title owned.
  const AcquisitionAccount.signedIn({int? balance, bool ownsTitle = false})
    : this._(
        hasAccount: true,
        signedIn: true,
        balance: balance,
        ownsTitle: ownsTitle,
      );

  final bool hasAccount;
  final bool signedIn;

  /// Credit balance, null when unknown.
  final int? balance;
  final bool ownsTitle;
}

/// Why nothing can be offered.
enum UnavailableReason {
  /// The credit cost is missing, not a positive integer or above the cap.
  invalidCost,

  /// No valid acquire method remains after ignoring unknown ones.
  noValidMethod,

  /// Credits are the only route but the plugin has no account to pay from.
  noAccount,
}

/// What the primary action of the detail screen is.
sealed class PrimaryAction {
  const PrimaryAction();

  /// The button text, or for the explanation actions the sentence shown in
  /// place of a button.
  String get label;

  /// True when the action is a button the user can press.
  bool get isButton => true;

  /// True when pressing the action leads to a credit spend (always through
  /// the host confirmation).
  bool get spends => false;
}

/// The book is in the library: "Play".
final class PlayAction extends PrimaryAction {
  const PlayAction();
  @override
  String get label => 'Play';
}

/// The account owns the title: "Download", no credit is spent.
final class DownloadOwnedAction extends PrimaryAction {
  const DownloadOwnedAction();
  @override
  String get label => 'Download';
}

/// The title is free: "Download".
final class DownloadFreeAction extends PrimaryAction {
  const DownloadFreeAction();
  @override
  String get label => 'Download';
}

/// Credits pay and the balance covers them: "Use N credit(s)".
final class UseCreditsAction extends PrimaryAction {
  const UseCreditsAction(this.credits);
  final int credits;
  @override
  String get label => 'Use ${creditsText(credits)}';
  @override
  bool get spends => true;
}

/// The plugin account is signed out: "Sign in".
final class SignInAction extends PrimaryAction {
  const SignInAction();
  @override
  String get label => 'Sign in';
}

/// Credits could pay but the balance is short: "You have N credits".
final class NotEnoughCreditsAction extends PrimaryAction {
  const NotEnoughCreditsAction({required this.balance, required this.credits});
  final int balance;
  final int credits;
  @override
  String get label => 'You have ${creditsText(balance)}';
  @override
  bool get isButton => false;
}

/// Credits could pay but the balance is unknown: no spend is offered until an
/// account refresh knows it.
final class BalanceUnknownAction extends PrimaryAction {
  const BalanceUnknownAction(this.credits);
  final int credits;
  @override
  String get label => 'Your credit balance is unknown';
  @override
  bool get isButton => false;
}

/// Credits could pay but whether the book is already in the library is
/// unknown (the lookup failed): no spend is offered until a retry knows it.
final class LibraryUnknownAction extends PrimaryAction {
  const LibraryUnknownAction(this.credits);
  final int credits;
  @override
  String get label => 'Could not check your library';
  @override
  bool get isButton => false;
}

/// Nothing can be offered.
final class UnavailableAction extends PrimaryAction {
  const UnavailableAction(this.reason);
  final UnavailableReason reason;
  @override
  String get label => switch (reason) {
    UnavailableReason.invalidCost =>
      'This title cannot be offered: its details are invalid',
    UnavailableReason.noValidMethod =>
      'This title cannot be obtained in this app',
    UnavailableReason.noAccount => 'This title cannot be obtained in this app',
  };
  @override
  bool get isButton => false;
}

/// "1 credit" or "N credits".
String creditsText(int count) => count == 1 ? '1 credit' : '$count credits';

/// What details say about obtaining the title, for contradiction checks.
enum DetailsSay { owned, free, credit, nothing }

/// The search badge disagreed with the details. Details win; this is kept so
/// the screen can say so and the audit can note it.
final class CostContradiction {
  const CostContradiction({
    required this.searchSaid,
    required this.detailsSay,
    this.detailsCredits,
  });

  /// What the search badge hinted.
  final SearchBadge searchSaid;

  /// What the details (and account) say.
  final DetailsSay detailsSay;

  /// The cost from details when [detailsSay] is [DetailsSay.credit].
  final int? detailsCredits;

  @override
  bool operator ==(Object other) =>
      other is CostContradiction &&
      other.searchSaid == searchSaid &&
      other.detailsSay == detailsSay &&
      other.detailsCredits == detailsCredits;

  @override
  int get hashCode => Object.hash(searchSaid, detailsSay, detailsCredits);

  @override
  String toString() =>
      'CostContradiction(${searchSaid.label} vs ${detailsSay.name}'
      '${detailsCredits == null ? '' : ' $detailsCredits'})';
}

/// The cost authority's answer.
final class CostDecision {
  const CostDecision({
    required this.action,
    this.contradiction,
    this.creditCost,
    this.ignoredMethodCount = 0,
    this.priceDropped = false,
  });

  final PrimaryAction action;

  /// Non-null when the search badge contradicted the details.
  final CostContradiction? contradiction;

  /// The validated credit cost from details, null when none.
  final int? creditCost;

  /// How many declared methods were ignored (unknown or non-credit). Their
  /// names are never kept.
  final int ignoredMethodCount;

  /// True when a price was present and dropped. The price is never kept.
  final bool priceDropped;

  /// Every text this decision can show.
  List<String> get texts => [
    action.label,
    if (contradiction != null) contradiction.toString(),
  ];
}

/// What the host does with an acquire method named by a caller.
enum AcquireMethodVerdict { credit, free, rejected }

/// The cost authority. Stateless.
final class CostAuthority {
  const CostAuthority();

  /// Derives the primary action.
  ///
  /// [searchBadge] is the search result's hint; it is only compared with the
  /// outcome and never used to compute a cost or an action. A null
  /// [inLibrary] means the library lookup failed: a spend becomes
  /// [LibraryUnknownAction] (the user may already have the book); actions
  /// that spend nothing stay.
  CostDecision derive({
    required AcquisitionDetails details,
    required AcquisitionAccount account,
    bool? inLibrary = false,
    SearchBadge? searchBadge,
  }) {
    var ignored = 0;
    var hasFree = false;
    var hasCredit = false;
    for (final m in details.methods) {
      switch (m) {
        case 'free':
          hasFree = true;
        case 'credit':
          hasCredit = true;
        default:
          ignored++;
      }
    }
    final cost = hasCredit ? _validCost(details.credits) : null;
    final costInvalid = hasCredit && cost == null;

    final DetailsSay says;
    if (account.ownsTitle) {
      says = DetailsSay.owned;
    } else if (hasFree && !costInvalid) {
      says = DetailsSay.free;
    } else if (cost != null) {
      says = DetailsSay.credit;
    } else {
      says = DetailsSay.nothing;
    }

    PrimaryAction action;
    if (inLibrary ?? false) {
      action = const PlayAction();
    } else if (account.ownsTitle) {
      action = const DownloadOwnedAction();
    } else if (costInvalid) {
      action = const UnavailableAction(UnavailableReason.invalidCost);
    } else if (hasFree) {
      action = const DownloadFreeAction();
    } else if (cost != null) {
      action = _creditAction(cost, account);
    } else {
      action = _withoutMethod(details, account);
    }
    if (inLibrary == null && action is UseCreditsAction) {
      action = LibraryUnknownAction(action.credits);
    }

    return CostDecision(
      action: action,
      contradiction: _contradiction(searchBadge, says, cost),
      creditCost: cost,
      ignoredMethodCount: ignored,
      priceDropped: details.hasPrice,
    );
  }

  /// Checks a method a caller wants to acquire with. Only `credit` may spend;
  /// `free` needs no acquire call; anything else is a plugin fault.
  AcquireMethodVerdict checkAcquireMethod(String method) => switch (method) {
    'credit' => AcquireMethodVerdict.credit,
    'free' => AcquireMethodVerdict.free,
    _ => AcquireMethodVerdict.rejected,
  };

  /// No method is left. A store may list `credit` only while the account can
  /// pay with it, so a title that costs credits still says what is missing:
  /// the sign-in or the credits. It never offers a spend.
  PrimaryAction _withoutMethod(
    AcquisitionDetails details,
    AcquisitionAccount account,
  ) {
    final cost = _validCost(details.credits);
    final action = cost == null ? null : _creditAction(cost, account);
    return switch (action) {
      SignInAction() || NotEnoughCreditsAction() => action!,
      _ => const UnavailableAction(UnavailableReason.noValidMethod),
    };
  }

  PrimaryAction _creditAction(int cost, AcquisitionAccount account) {
    if (!account.hasAccount) {
      return const UnavailableAction(UnavailableReason.noAccount);
    }
    if (!account.signedIn) return const SignInAction();
    final balance = account.balance;
    if (balance == null) return BalanceUnknownAction(cost);
    if (balance < cost) {
      return NotEnoughCreditsAction(
        balance: balance < 0 ? 0 : balance,
        credits: cost,
      );
    }
    return UseCreditsAction(cost);
  }

  CostContradiction? _contradiction(
    SearchBadge? badge,
    DetailsSay says,
    int? cost,
  ) {
    if (badge == null) return null;
    final agrees = switch (badge.kind) {
      SearchBadgeKind.owned => says == DetailsSay.owned,
      SearchBadgeKind.free ||
      SearchBadgeKind.freeText => says == DetailsSay.free,
      SearchBadgeKind.credits =>
        says == DetailsSay.credit && badge.credits == cost,
      SearchBadgeKind.play || SearchBadgeKind.inLibrary => true,
    };
    if (agrees) return null;
    return CostContradiction(
      searchSaid: badge,
      detailsSay: says,
      detailsCredits: says == DetailsSay.credit ? cost : null,
    );
  }
}

int? _validCost(Object? raw) {
  if (raw is! num) return null;
  if (raw is double && (raw.isNaN || raw.isInfinite || raw != raw.truncate())) {
    return null;
  }
  final value = raw.toInt();
  if (value < 1 || value > ContractLimits.maxCredits) return null;
  return value;
}
