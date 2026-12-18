import 'package:golpo/features/plugins/providers/plugin_models.dart';

// Every word the Plugins list shows or announces, in one place. Host-supplied
// text (a plugin's name and publisher, a revocation message) is passed
// through as plain text and never interpreted.

/// The label of the "Golpo" trust badge (first-party plugins).
const trustBadgeFirstParty = 'Golpo';

/// The label of the badge on every other plugin.
const trustBadgeUnverified = 'Unverified';

/// What a screen reader says for the trust level.
String trustSpoken(PluginTrust trust) => switch (trust) {
  PluginTrust.firstParty => 'first-party plugin',
  PluginTrust.unverified => 'unverified plugin',
};

/// The badge text of [trust].
String trustBadgeLabel(PluginTrust trust) => switch (trust) {
  PluginTrust.firstParty => trustBadgeFirstParty,
  PluginTrust.unverified => trustBadgeUnverified,
};

/// The chip label of a capability.
String capabilityLabel(PluginCapability c) => switch (c) {
  PluginCapability.search => 'Search',
  PluginCapability.source => 'Source',
  PluginCapability.account => 'Account',
  PluginCapability.metadata => 'Metadata',
  PluginCapability.progressSync => 'Progress sync',
  PluginCapability.texts => 'Texts',
};

/// What a screen reader says for a capability chip ("Texts capability").
String capabilitySpoken(PluginCapability c) =>
    '${capabilityLabel(c)} capability';

/// The capabilities in the order the chips show them (the enum's order).
List<PluginCapability> orderedCapabilities(Set<PluginCapability> all) => [
  for (final c in PluginCapability.values)
    if (all.contains(c)) c,
];

/// How serious a status is, for its colour. The words carry the meaning;
/// colour only backs them up.
enum PluginStatusTone { good, neutral, attention, problem }

/// A status line: the [label] and an optional explanation under it.
final class PluginStatusText {
  const PluginStatusText(this.label, this.tone, {this.detail});
  final String label;
  final String? detail;
  final PluginStatusTone tone;

  /// The label and detail as one sentence for a screen reader.
  String get spoken => detail == null ? label : '$label. $detail';
}

/// The status of [p]: a suspension shows only while the plugin would
/// otherwise be running.
///
/// A suspension says why: a credit-drop pause gives the host's sentence of
/// [alert] (naming the plugin and the credits lost) while that alert is
/// unacknowledged, and a plain reason after that.
PluginStatusText statusOf(InstalledPluginView p, {CreditAlertView? alert}) {
  final suspension = p.suspension;
  if (p.state is PluginUiEnabled && suspension != null) {
    return switch (suspension.kind) {
      PluginSuspensionKind.repeatedFaults => const PluginStatusText(
        'Paused after repeated errors',
        PluginStatusTone.attention,
        detail: 'It failed several times in a few minutes',
      ),
      PluginSuspensionKind.unexplainedCreditDrop => PluginStatusText(
        'Paused after an unexpected credit drop',
        PluginStatusTone.attention,
        detail:
            alert?.message ??
            'Its credit balance dropped without your confirmation',
      ),
    };
  }
  return switch (p.state) {
    PluginUiEnabled() => const PluginStatusText(
      'Enabled',
      PluginStatusTone.good,
    ),
    PluginUiDisabled() => const PluginStatusText(
      'Disabled',
      PluginStatusTone.neutral,
    ),
    PluginUiNeedsUpdate(:final need) => PluginStatusText(
      'Needs update',
      PluginStatusTone.attention,
      detail: switch (need) {
        PluginUpdateNeed.updateApp => 'Update Golpo to use this plugin',
        PluginUpdateNeed.updatePlugin =>
          'This plugin is too old for this version of Golpo',
      },
    ),
    PluginUiDamaged() => const PluginStatusText(
      'Damaged',
      PluginStatusTone.problem,
      detail: 'This plugin is damaged or has been tampered with',
    ),
    PluginUiLocked(:final message) => PluginStatusText(
      message,
      PluginStatusTone.problem,
    ),
    PluginUiRevocationUnverified() => const PluginStatusText(
      'Not checked yet',
      PluginStatusTone.attention,
      detail:
          "Golpo can't verify its list of blocked plugins, so this plugin "
          'stays off for now',
    ),
  };
}

/// Whether the toggle can be used: only a plugin the user can switch on or
/// off. Locked, damaged, outdated and unchecked plugins cannot be enabled.
bool canToggle(PluginUiState state) =>
    state is PluginUiEnabled || state is PluginUiDisabled;

/// The line under the name: version and publisher.
String metaLine(InstalledPluginView p) {
  final publisher = p.publisher;
  final parts = [
    if (p.version != null) 'Version ${p.version}',
    if (publisher != null && publisher.isNotEmpty) publisher,
  ];
  return parts.join(' · ');
}

/// What the row announces as one node: name, trust level and state.
String rowSpoken(InstalledPluginView p, {CreditAlertView? alert}) =>
    '${p.name}, ${trustSpoken(p.trust)}, ${statusOf(p, alert: alert).spoken}';

/// The message after a switch was refused, failed or found no plugin; empty
/// when there is nothing to say.
String toggleOutcomeMessage(String name, PluginToggleOutcome outcome) =>
    switch (outcome) {
      PluginToggled() || PluginToggleUnchanged() => '',
      PluginToggleRefused(:final state) =>
        "$name can't be turned on: ${_refusal(state)}",
      PluginToggleUnknown() => '$name is no longer installed',
      PluginToggleFailed() => "Couldn't change $name. Try again.",
    };

String _refusal(PluginUiState state) => switch (state) {
  PluginUiLocked(:final message) => message,
  PluginUiDamaged() => 'it is damaged or has been tampered with',
  PluginUiNeedsUpdate(:final need) => switch (need) {
    PluginUpdateNeed.updateApp => 'it needs a newer version of Golpo',
    PluginUpdateNeed.updatePlugin => 'it needs to be updated',
  },
  PluginUiRevocationUnverified() =>
    "Golpo can't verify its list of blocked plugins yet",
  PluginUiEnabled() || PluginUiDisabled() => 'try again',
};

/// The title of the state shown when the plugin host could not start; the
/// reason follows it in plain words (design W9).
const pluginsCouldNotStartTitle = 'Plugins could not start';

/// Under the reason: the rest of the app is not affected.
const pluginsCouldNotStartHint =
    'The library, the player and the rest of Settings still work.';

/// The message after "Restore built-in plugins".
String restoreOutcomeMessage(RestoreBuiltInsOutcome outcome) =>
    switch (outcome) {
      BuiltInsRestored(:final problems) when problems.isNotEmpty =>
        "Some built-in plugins couldn't be restored",
      BuiltInsRestored(:final restored) when restored.isEmpty =>
        'There are no built-in plugins to restore',
      BuiltInsRestored() => 'Built-in plugins restored',
      BuiltInsRestoreFailed() =>
        "Couldn't restore the built-in plugins. Try again.",
    };
