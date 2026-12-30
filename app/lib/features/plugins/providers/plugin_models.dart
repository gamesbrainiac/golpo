import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

export 'package:golpo/features/plugins/providers/plugin_host_port.dart'
    show PluginInstallInfo, PluginTrust;
export 'package:golpo_core/golpo_core.dart' show PluginCapability;

// The view models of the plugin screens. They carry only what a screen
// shows; the mapping from host types lives here, in exhaustive switches, so
// a state, reason or alert kind added to the host does not compile until
// someone decides how the UI shows it.

/// What stops a "needs update" plugin from running.
enum PluginUpdateNeed {
  /// The plugin needs a newer Golpo.
  updateApp,

  /// The plugin is too old for this Golpo.
  updatePlugin,
}

/// The state of an installed plugin as the UI shows it.
sealed class PluginUiState {
  const PluginUiState();

  /// Whether the plugin can run now.
  bool get isEnabled => this is PluginUiEnabled;
}

/// On and running.
final class PluginUiEnabled extends PluginUiState {
  const PluginUiEnabled();
}

/// Switched off by the user.
final class PluginUiDisabled extends PluginUiState {
  const PluginUiDisabled();
}

/// Made incompatible by an app update (or too old for this app).
final class PluginUiNeedsUpdate extends PluginUiState {
  const PluginUiNeedsUpdate(this.need);
  final PluginUpdateNeed need;
}

/// The installed files do not match their record. [reason] is a short code
/// from the host, not for display.
final class PluginUiDamaged extends PluginUiState {
  const PluginUiDamaged(this.reason);
  final String reason;
}

/// Disabled by Golpo's revocation list. [message] is the host's text
/// ("Disabled by Golpo: " plus the reason) and [reason] the list's reason alone.
final class PluginUiLocked extends PluginUiState {
  const PluginUiLocked({required this.reason, required this.message});
  final String reason;
  final String message;
}

/// The revocation list could not be read, so the plugin stays off until it
/// can be checked.
final class PluginUiRevocationUnverified extends PluginUiState {
  const PluginUiRevocationUnverified();
}

/// Maps the host's state to the UI's. Exhaustive on purpose.
PluginUiState mapPluginState(PluginState state) => switch (state) {
  PluginEnabled() => const PluginUiEnabled(),
  PluginDisabledByUser() => const PluginUiDisabled(),
  PluginNeedsUpdate(:final kind) => PluginUiNeedsUpdate(switch (kind) {
    NeedsUpdateKind.appTooOld => PluginUpdateNeed.updateApp,
    NeedsUpdateKind.pluginTooOld => PluginUpdateNeed.updatePlugin,
  }),
  PluginInstallDamaged(:final reason) => PluginUiDamaged(reason),
  PluginLocked(:final reason, :final message) => PluginUiLocked(
    reason: reason,
    message: message,
  ),
  PluginRevocationUnverified() => const PluginUiRevocationUnverified(),
};

/// Why a plugin is paused.
enum PluginSuspensionKind { repeatedFaults, unexplainedCreditDrop }

/// A paused ("suspended") plugin.
final class PluginSuspensionInfo {
  const PluginSuspensionInfo({required this.kind, required this.since});
  final PluginSuspensionKind kind;
  final DateTime since;
}

PluginSuspensionInfo? _suspensionOf(PluginSuspension? s) => s == null
    ? null
    : PluginSuspensionInfo(
        kind: switch (s.reason) {
          SuspensionReason.repeatedFaults =>
            PluginSuspensionKind.repeatedFaults,
          SuspensionReason.unexplainedCreditDrop =>
            PluginSuspensionKind.unexplainedCreditDrop,
        },
        since: s.since,
      );

/// One installed plugin, as the list and detail screens show it.
final class InstalledPluginView {
  const InstalledPluginView({
    required this.pluginId,
    required this.name,
    required this.version,
    required this.trust,
    required this.publisher,
    required this.capabilities,
    required this.state,
    required this.userEnabled,
    this.signerKeyId,
    this.iconPath,
    this.suspension,
    this.networkDomains = const [],
    this.signInDomains = const [],
    this.usesSecureStorage = false,
    this.settings = const [],
    this.secretSettings = const [],
    this.anyWebsiteAllowed = false,
  });

  /// Joins a record's [info] (null when the record is unreadable) with the
  /// run [status].
  factory InstalledPluginView.from(
    PluginStatus status,
    PluginInstallInfo? info,
  ) => InstalledPluginView(
    pluginId: status.pluginId,
    name: info?.name ?? status.name ?? status.pluginId,
    version: info?.version ?? status.version,
    // A plugin without a readable record is never shown as first-party.
    trust: info?.trust ?? PluginTrust.unverified,
    publisher: info?.publisher,
    capabilities: info?.capabilities ?? const {},
    state: mapPluginState(status.state),
    userEnabled: status.userEnabled,
    signerKeyId: info?.signerKeyId,
    iconPath: info?.iconPath,
    suspension: _suspensionOf(status.suspension),
    networkDomains: info?.networkDomains ?? const [],
    anyWebsiteAllowed: info?.anyWebsiteAllowed ?? false,
    signInDomains: info?.signInDomains ?? const [],
    usesSecureStorage: info?.usesSecureStorage ?? false,
    // Secret settings are kept out of the ordinary rows: they have their own
    // list and their own row, which shows only "Set" or "Not set".
    settings: [
      for (final s in info?.settings ?? const <SettingField>[])
        if (s.type != SettingType.secret) s,
    ],
    secretSettings: [
      for (final s in info?.settings ?? const <SettingField>[])
        if (s.type == SettingType.secret) s,
    ],
  );

  final String pluginId;
  final String name;
  final String? version;
  final PluginTrust trust;
  final String? publisher;
  final Set<PluginCapability> capabilities;
  final PluginUiState state;

  /// The value of the enable switch.
  final bool userEnabled;
  final String? signerKeyId;
  final String? iconPath;
  final PluginSuspensionInfo? suspension;

  /// Hosts the plugin may connect to, as declared (exact or `*.` patterns).
  final List<String> networkDomains;

  /// Whether the user allowed it any website beside [networkDomains].
  final bool anyWebsiteAllowed;

  /// Whether the user has that choice: only for a plugin that lists its
  /// websites. One that declares any website has the access already, and one
  /// that declares none never gets any.
  bool get offersAnyWebsite =>
      networkDomains.isNotEmpty && !networkDomains.contains(anyHostPermission);

  /// Whether the user's choice is what lets it contact any website.
  bool get anyWebsiteByUser => offersAnyWebsite && anyWebsiteAllowed;

  /// Whether it may hold keys the user entered.
  bool get holdsKeys => usesSecureStorage || secretSettings.isNotEmpty;

  /// Hosts its sign-in sheet may open.
  final List<String> signInDomains;
  final bool usesSecureStorage;

  /// The declared settings, in manifest order.
  final List<SettingField> settings;

  /// The declared `secret` settings, in manifest order. Never in [settings].
  final List<SettingField> secretSettings;

  /// Whether the detail screen shows an account card.
  bool get hasAccount => capabilities.contains(PluginCapability.account);

  bool get isSuspended => suspension != null;

  @override
  bool operator ==(Object other) =>
      other is InstalledPluginView &&
      other.pluginId == pluginId &&
      other.name == name &&
      other.version == version &&
      other.trust == trust &&
      other.publisher == publisher &&
      other.signerKeyId == signerKeyId &&
      other.iconPath == iconPath &&
      other.userEnabled == userEnabled &&
      other.usesSecureStorage == usesSecureStorage &&
      other.anyWebsiteAllowed == anyWebsiteAllowed &&
      _sameSettings(other.settings, settings) &&
      _sameSettings(other.secretSettings, secretSettings) &&
      _sameList(other.networkDomains, networkDomains) &&
      _sameList(other.signInDomains, signInDomains) &&
      other.suspension?.kind == suspension?.kind &&
      other.suspension?.since == suspension?.since &&
      _sameState(other.state, state) &&
      other.capabilities.length == capabilities.length &&
      other.capabilities.containsAll(capabilities);

  @override
  int get hashCode => Object.hash(pluginId, name, version, userEnabled);

  @override
  String toString() => 'InstalledPluginView($pluginId, $state)';
}

bool _sameList(List<String> a, List<String> b) =>
    a.length == b.length &&
    [for (final (i, x) in a.indexed) x == b[i]].every((e) => e);

bool _sameSettings(List<SettingField> a, List<SettingField> b) =>
    a.length == b.length &&
    [for (final (i, x) in a.indexed) x == b[i]].every((e) => e);

bool _sameState(PluginUiState a, PluginUiState b) => switch ((a, b)) {
  (PluginUiEnabled(), PluginUiEnabled()) => true,
  (PluginUiDisabled(), PluginUiDisabled()) => true,
  (PluginUiNeedsUpdate(need: final x), PluginUiNeedsUpdate(need: final y)) =>
    x == y,
  (PluginUiDamaged(reason: final x), PluginUiDamaged(reason: final y)) =>
    x == y,
  (
    PluginUiLocked(reason: final x, message: final m),
    PluginUiLocked(reason: final y, message: final n),
  ) =>
    x == y && m == n,
  (PluginUiRevocationUnverified(), PluginUiRevocationUnverified()) => true,
  _ => false,
};

/// Orders plugins by display name (case-insensitive), then by id.
int comparePlugins(InstalledPluginView a, InstalledPluginView b) {
  final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return byName != 0 ? byName : a.pluginId.compareTo(b.pluginId);
}

/// Whether the plugin is signed in, as the account card shows it.
enum AccountSignIn { unknown, signedOut, signedIn, authRequired }

/// Why the last account refresh failed.
enum AccountRefreshFailureKind {
  /// The store wants the user to sign in again.
  signInNeeded,

  /// No connection or the store did not answer.
  offline,

  /// Asked too often.
  rateLimited,

  /// The plugin is off or paused.
  unavailable,

  /// Anything else (the plugin faulted or reported an error).
  other,
}

final class AccountRefreshFailure {
  const AccountRefreshFailure(this.kind, {this.pluginMessage});
  final AccountRefreshFailureKind kind;

  /// The plugin's own message (plain text, at most 200 characters); show it
  /// attributed to the plugin, never as markup.
  final String? pluginMessage;

  @override
  bool operator ==(Object other) =>
      other is AccountRefreshFailure &&
      other.kind == kind &&
      other.pluginMessage == pluginMessage;

  @override
  int get hashCode => Object.hash(kind, pluginMessage);
}

AccountRefreshFailure mapAccountFailure(GatewayError error) =>
    AccountRefreshFailure(switch (error.code) {
      GatewayErrorCode.authRequired => AccountRefreshFailureKind.signInNeeded,
      GatewayErrorCode.network => AccountRefreshFailureKind.offline,
      GatewayErrorCode.rateLimited => AccountRefreshFailureKind.rateLimited,
      GatewayErrorCode.disabled ||
      GatewayErrorCode.suspended => AccountRefreshFailureKind.unavailable,
      _ => AccountRefreshFailureKind.other,
    }, pluginMessage: error.message);

/// The cached account summary of one plugin. After a failed refresh the
/// last-known values stay and [lastRefreshFailure] says why they may be old.
final class AccountView {
  const AccountView({
    required this.signIn,
    this.displayName,
    this.creditBalance,
    this.ownedCount,
    this.updatedAt,
    this.refreshing = false,
    this.lastRefreshFailure,
  });

  factory AccountView.fromSnapshot(PluginAccountSnapshot s) => AccountView(
    signIn: switch (s.state) {
      PluginAccountState.unknown => AccountSignIn.unknown,
      PluginAccountState.signedOut => AccountSignIn.signedOut,
      PluginAccountState.signedIn => AccountSignIn.signedIn,
      PluginAccountState.authRequired => AccountSignIn.authRequired,
    },
    displayName: s.summary?.displayName,
    creditBalance: s.summary?.creditBalance,
    ownedCount: s.summary?.ownedCount,
    updatedAt: s.updatedAt,
  );

  final AccountSignIn signIn;
  final String? displayName;
  final int? creditBalance;
  final int? ownedCount;
  final DateTime? updatedAt;

  /// A refresh is running.
  final bool refreshing;
  final AccountRefreshFailure? lastRefreshFailure;

  AccountView copyWith({
    bool? refreshing,
    AccountRefreshFailure? lastRefreshFailure,
    bool clearFailure = false,
  }) => AccountView(
    signIn: signIn,
    displayName: displayName,
    creditBalance: creditBalance,
    ownedCount: ownedCount,
    updatedAt: updatedAt,
    refreshing: refreshing ?? this.refreshing,
    lastRefreshFailure: clearFailure
        ? null
        : (lastRefreshFailure ?? this.lastRefreshFailure),
  );

  @override
  bool operator ==(Object other) =>
      other is AccountView &&
      other.signIn == signIn &&
      other.displayName == displayName &&
      other.creditBalance == creditBalance &&
      other.ownedCount == ownedCount &&
      other.updatedAt == updatedAt &&
      other.refreshing == refreshing &&
      other.lastRefreshFailure == lastRefreshFailure;

  @override
  int get hashCode => Object.hash(
    signIn,
    displayName,
    creditBalance,
    ownedCount,
    updatedAt,
    refreshing,
    lastRefreshFailure,
  );
}

/// Why a credit alert was raised.
enum CreditAlertCause { unconfirmedSpend, exceededConfirmation }

/// An unacknowledged (or, when asked for, acknowledged) credit alert.
final class CreditAlertView {
  const CreditAlertView({
    required this.id,
    required this.pluginId,
    required this.pluginName,
    required this.cause,
    required this.creditsLost,
    required this.message,
    required this.hint,
    required this.raisedAt,
    required this.acknowledged,
  });

  factory CreditAlertView.from(CreditAlert alert, String pluginName) =>
      CreditAlertView(
        id: alert.id,
        pluginId: alert.pluginId,
        pluginName: pluginName,
        cause: switch (alert.kind) {
          CreditAlertKind.unconfirmedSpend => CreditAlertCause.unconfirmedSpend,
          CreditAlertKind.exceededConfirmation =>
            CreditAlertCause.exceededConfirmation,
        },
        creditsLost: alert.creditsLost,
        message: alert.describe(pluginName),
        hint: alert.hint,
        raisedAt: alert.raisedAt,
        acknowledged: alert.acknowledged,
      );

  final int id;
  final String pluginId;
  final String pluginName;
  final CreditAlertCause cause;
  final int creditsLost;

  /// The host's sentence naming the plugin and the credits.
  final String message;

  /// What the user can do about it.
  final String hint;
  final DateTime raisedAt;
  final bool acknowledged;

  @override
  bool operator ==(Object other) =>
      other is CreditAlertView &&
      other.id == id &&
      other.pluginId == pluginId &&
      other.pluginName == pluginName &&
      other.acknowledged == acknowledged;

  @override
  int get hashCode => Object.hash(id, pluginId, acknowledged);
}

/// Where a bundled plugin stands.
enum BuiltInStatus {
  /// Installed now.
  installed,

  /// Installed once and removed by the user ("Restore built-in plugins"
  /// brings it back).
  removedByUser,

  /// Never installed on this device.
  available,
}

/// One built-in (bundled first-party) plugin.
final class BuiltInPluginEntry {
  const BuiltInPluginEntry({
    required this.pluginId,
    required this.name,
    required this.bundledVersion,
    required this.status,
    this.description = '',
    this.installedVersion,
    this.updateAvailable = false,
    this.onlyOnRequest = false,
  });

  final String pluginId;

  /// The installed plugin's name, or the name the bundled index gives one
  /// that is not installed.
  final String name;

  /// What the bundled index says the plugin does; empty when it says nothing.
  final String description;
  final String bundledVersion;
  final String? installedVersion;
  final BuiltInStatus status;

  /// The app ships a newer version than the installed one.
  final bool updateAvailable;

  /// Only the user installs it, also where the app installs its other plugins
  /// by itself (`BundledPluginPackage.onlyOnRequest`).
  final bool onlyOnRequest;

  @override
  bool operator ==(Object other) =>
      other is BuiltInPluginEntry &&
      other.pluginId == pluginId &&
      other.name == name &&
      other.description == description &&
      other.bundledVersion == bundledVersion &&
      other.installedVersion == installedVersion &&
      other.status == status &&
      other.updateAvailable == updateAvailable &&
      other.onlyOnRequest == onlyOnRequest;

  @override
  int get hashCode => Object.hash(pluginId, bundledVersion, status);
}

// ---------------------------------------------------------------------------
// Outcomes of the actions.

/// The result of switching a plugin on or off.
sealed class PluginToggleOutcome {
  const PluginToggleOutcome();
}

/// The switch changed ([enabled] is the new position).
final class PluginToggled extends PluginToggleOutcome {
  const PluginToggled({required this.enabled});
  final bool enabled;
}

/// Already in the asked position.
final class PluginToggleUnchanged extends PluginToggleOutcome {
  const PluginToggleUnchanged();
}

/// The plugin cannot be enabled in [state] (locked, damaged, needs update,
/// revocation unverified).
final class PluginToggleRefused extends PluginToggleOutcome {
  const PluginToggleRefused(this.state);
  final PluginUiState state;
}

/// The plugin is not installed any more.
final class PluginToggleUnknown extends PluginToggleOutcome {
  const PluginToggleUnknown();
}

/// The host call failed unexpectedly.
final class PluginToggleFailed extends PluginToggleOutcome {
  const PluginToggleFailed();
}

/// The result of removing a plugin.
sealed class PluginRemoveOutcome {
  const PluginRemoveOutcome({
    this.cancelledDownloads = 0,
    this.detailsNotRemoved = false,
  });

  /// The user asked to remove the details the plugin added, the plugin was
  /// removed, and removing the details failed: they stay (design D9).
  final bool detailsNotRemoved;

  /// How many of the plugin's in-progress downloads were cancelled before
  /// the removal (owner decision of 2026-12-23).
  final int cancelledDownloads;
}

final class PluginRemoved extends PluginRemoveOutcome {
  const PluginRemoved({
    this.remoteSession = RemoteSessionStatus.notNeeded,
    super.cancelledDownloads,
    super.detailsNotRemoved,
  });

  /// How signing out of the store went.
  final RemoteSessionStatus remoteSession;
}

/// How the remote sign-out that comes first in a removal went.
enum RemoteSessionStatus {
  /// Not tried (no account, or not signed in).
  notNeeded,

  /// The store session was ended.
  signedOut,

  /// The plugin could not end it (offline, error, plugin off).
  failed,

  /// It did not finish in time.
  timedOut;

  /// Whether the store session may still be valid.
  bool get mayRemain => this == failed || this == timedOut;
}

RemoteSessionStatus mapRemoteSignOut(RemoteSignOut s) => switch (s) {
  RemoteSignOut.notNeeded => RemoteSessionStatus.notNeeded,
  RemoteSignOut.done => RemoteSessionStatus.signedOut,
  RemoteSignOut.failed => RemoteSessionStatus.failed,
  RemoteSignOut.timedOut => RemoteSessionStatus.timedOut,
};

/// Removed, but some data could not be wiped (the host retries on next
/// start). [failedSteps] names the host's wipe steps.
final class PluginRemovedWithLeftovers extends PluginRemoveOutcome {
  const PluginRemovedWithLeftovers(
    this.failedSteps, {
    this.remoteSession = RemoteSessionStatus.notNeeded,
    super.cancelledDownloads,
    super.detailsNotRemoved,
  });
  final List<String> failedSteps;
  final RemoteSessionStatus remoteSession;
}

final class PluginRemoveNotInstalled extends PluginRemoveOutcome {
  const PluginRemoveNotInstalled({super.cancelledDownloads});
}

/// A newer removal of the same plugin took over.
final class PluginRemoveSuperseded extends PluginRemoveOutcome {
  const PluginRemoveSuperseded({super.cancelledDownloads});
}

/// The removal failed; the plugin stays installed.
final class PluginRemoveFailed extends PluginRemoveOutcome {
  const PluginRemoveFailed({super.cancelledDownloads});
}

/// The result of refreshing one plugin's account.
sealed class AccountRefreshOutcome {
  const AccountRefreshOutcome();
}

final class AccountRefreshed extends AccountRefreshOutcome {
  const AccountRefreshed();
}

final class AccountRefreshFailed extends AccountRefreshOutcome {
  const AccountRefreshFailed(this.failure);
  final AccountRefreshFailure failure;
}

/// The result of acknowledging a credit alert.
enum AcknowledgeOutcome { acknowledged, notFound, failed }

/// The result of "Restore built-in plugins".
sealed class RestoreBuiltInsOutcome {
  const RestoreBuiltInsOutcome();
}

/// Done: [restored] ids were installed again; [problems] ids could not be.
final class BuiltInsRestored extends RestoreBuiltInsOutcome {
  const BuiltInsRestored({required this.restored, required this.problems});
  final List<String> restored;
  final List<String> problems;
}

final class BuiltInsRestoreFailed extends RestoreBuiltInsOutcome {
  const BuiltInsRestoreFailed();
}

/// The result of installing an offered plugin.
enum OfferedInstallOutcome {
  /// It is installed (now, or it already was).
  installed,

  /// The user did not accept the consent screen; nothing was installed.
  cancelled,

  /// The package was refused or could not be installed; nothing changed.
  failed,
}
