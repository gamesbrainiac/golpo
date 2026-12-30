/// The update permission-diff sheet (task 6.9 of add-plugin-runtime;
/// plugin-management spec, "Updates with permission re-consent": "the user
/// MUST approve a screen showing only the added and removed permissions
/// first").
///
/// Shown by `ConsentSheetController` for an update whose
/// [UpdateConsentDetails.fullConsent] is false (an update that needs the
/// full install consent shows that sheet instead). Everything comes from the
/// host's [ConsentRequest] and its [PermissionDiff]; the app derives no
/// permission itself. Added permissions come first, then removed ones, then
/// the permissions that stay (collapsed), and Update and Cancel come last,
/// so a screen reader reaches what is new before the accept control.
/// Nothing is installed unless the user taps Update; Cancel, the barrier,
/// back, a swipe, the app going to the background and the host's consent
/// timeout all decline, and the installed version keeps running.
library;

import 'package:golpo/features/plugins/add/consent_parts.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

const diffUpdateLabel = 'Update';
const diffCancelLabel = 'Cancel';
const diffAddedHeading = 'New access';
const diffRemovedHeading = 'No longer has access';
const diffUnchangedHeading = 'Stays the same';
const diffNothingNewLine = 'This update does not ask for any new access.';

/// Spec text ("New: can contact analytics.example.com").
String diffNewNetworkLine(String domain) => isWildcardDomain(domain)
    ? 'New: can contact $domain. ${wildcardExplanation(domain)}'
    : 'New: can contact ${_website(domain)}';

String diffRemovedNetworkLine(String domain) =>
    'Removed: can contact ${_website(domain)}';

String _website(String domain) =>
    domain == anyHostPermission ? 'any website' : domain;

String diffTitle(ConsentRequest request) =>
    'Update ${request.name} to ${request.version}?';

String diffSubtitle(String installed, String next) =>
    'From version $installed to version $next';

String diffUnchangedToggle(int count) =>
    count == 1 ? 'Stays the same (1)' : 'Stays the same ($count)';

/// Shown when the update's trust is lower than the installed version's.
const diffTrustLoweredWarning =
    'This update is no longer made by Golpo. Golpo cannot confirm who made it.';

const diffSheetKey = ValueKey('permission-diff-sheet');
const diffAddedKey = ValueKey('permission-diff-added');
const diffRemovedKey = ValueKey('permission-diff-removed');
const diffUnchangedKey = ValueKey('permission-diff-unchanged');
const diffRiskKey = ValueKey('permission-diff-risk');
const diffUpdateKey = ValueKey('permission-diff-update');
const diffCancelKey = ValueKey('permission-diff-cancel');

const double _minTarget = 48;

class PermissionDiffSheet extends StatefulWidget {
  const PermissionDiffSheet({
    super.key,
    required this.request,
    required this.onAccept,
    this.armDelay = consentArmDelay,
    this.closeAfter,
    this.showProgressSync = progressSyncAvailable,
  });

  /// Whether progress sync is listed (see `progress_sync_visibility`).
  final bool showProgressSync;

  /// An update request ([ConsentRequest.update] is set).
  final ConsentRequest request;
  final VoidCallback onAccept;
  final Duration armDelay;

  /// Closes the sheet (declining) after this long, when set.
  final Duration? closeAfter;

  @override
  State<PermissionDiffSheet> createState() => _PermissionDiffSheetState();
}

class _PermissionDiffSheetState extends State<PermissionDiffSheet>
    with WidgetsBindingObserver, ConsentGuard<PermissionDiffSheet> {
  bool _riskAccepted = false;

  @override
  Duration get guardArmDelay => widget.armDelay;

  @override
  Duration? get guardCloseAfter => widget.closeAfter;

  UpdateConsentDetails get _update => widget.request.update!;
  PermissionDiff get _diff => _update.diff;

  /// Dropping from first-party to unverified needs the same risk tick as an
  /// unverified install.
  bool get _needsRisk => _diff.trustLowered;

  @override
  void initState() {
    super.initState();
    startConsentGuard();
  }

  @override
  void dispose() {
    stopConsentGuard();
    super.dispose();
  }

  bool get _canUpdate => armed && !closing && (!_needsRisk || _riskAccepted);

  void _accept() {
    if (!_canUpdate) return;
    closing = true;
    widget.onAccept();
    Navigator.of(context).pop();
  }

  /// Whether the sheet lists [c]; progress sync only while it is shown.
  bool _shown(PluginCapability c) =>
      isCapabilityShown(c, progressSyncShown: widget.showProgressSync);

  List<Widget> _added() {
    final d = _diff;
    return [
      if (d.addedNetworkDomains.contains(anyHostPermission))
        ConsentWarning(
          diffNewNetworkLine(anyHostPermission),
          key: consentAnyWebsiteKey,
          detail: anyWebsiteExplanation(keys: consentHoldsKeys(widget.request)),
        ),
      for (final c in d.addedCapabilities)
        if (_shown(c))
          ConsentLine('New: ${capabilityAccessLine(c)}', icon: Icons.add),
      for (final domain in namedDomains(d.addedNetworkDomains))
        ConsentLine(diffNewNetworkLine(domain), icon: Icons.add),
      for (final domain in d.addedSignInDomains)
        ConsentLine('New: ${signInDomainLine(domain)}', icon: Icons.add),
      if (d.secureStorageGained)
        const ConsentLine('New: $secureStorageLine', icon: Icons.add),
    ];
  }

  List<Widget> _removed() {
    final d = _diff;
    return [
      for (final c in d.removedCapabilities)
        if (_shown(c))
          ConsentLine(
            'Removed: ${capabilityAccessLine(c)}',
            icon: Icons.remove,
          ),
      for (final domain in d.removedNetworkDomains)
        ConsentLine(diffRemovedNetworkLine(domain), icon: Icons.remove),
      for (final domain in d.removedSignInDomains)
        ConsentLine('Removed: ${signInDomainLine(domain)}', icon: Icons.remove),
      if (d.secureStorageLost)
        const ConsentLine('Removed: $secureStorageLine', icon: Icons.remove),
    ];
  }

  /// What the new version declares and the installed one already had.
  List<Widget> _unchanged() {
    final d = _diff;
    final r = widget.request;
    return [
      for (final c in r.capabilities)
        if (!d.addedCapabilities.contains(c) && _shown(c))
          ConsentLine(capabilityAccessLine(c)),
      for (final domain in r.networkDomains)
        if (!d.addedNetworkDomains.contains(domain))
          ConsentLine(
            domain == anyHostPermission ? anyWebsiteLine : domain,
            icon: Icons.public,
          ),
      for (final domain in r.signInDomains)
        if (!d.addedSignInDomains.contains(domain))
          ConsentLine(signInDomainLine(domain), icon: Icons.login),
      if (r.usesSecureStorage && !d.secureStorageGained)
        const ConsentLine(secureStorageLine, icon: Icons.lock_outline),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final request = widget.request;
    final added = _added();
    final removed = _removed();
    final unchanged = _unchanged();
    return Column(
      key: diffSheetKey,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: GolpoSpacing.screenPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    diffTitle(request),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                Text(
                  diffSubtitle(_update.installedVersion, request.version),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.muted,
                  ),
                ),
                if (_diff.trustLowered)
                  const ConsentWarning(diffTrustLoweredWarning),
                if (_update.anyWebsite == AnyWebsiteAfterUpdate.ends)
                  const ConsentLine(
                    allowAnyWebsiteEndsLine,
                    icon: Icons.public_off,
                  ),
                if (added.isNotEmpty) ...[
                  const ConsentHeading(diffAddedHeading),
                  KeyedSubtree(
                    key: diffAddedKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: added,
                    ),
                  ),
                ] else if (removed.isEmpty &&
                    request.secretSettingLabels.isEmpty)
                  const ConsentLine(diffNothingNewLine),
                if (removed.isNotEmpty) ...[
                  const ConsentHeading(diffRemovedHeading),
                  KeyedSubtree(
                    key: diffRemovedKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: removed,
                    ),
                  ),
                ],
                ConsentKeys(
                  request.secretSettingLabels,
                  anyWebsite: request.reachesAnyWebsite,
                ),
                if (unchanged.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.md),
                    child: ExpansionTile(
                      key: diffUnchangedKey,
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: EdgeInsets.zero,
                      minTileHeight: _minTarget,
                      shape: const Border(),
                      collapsedShape: const Border(),
                      title: Text(
                        diffUnchangedToggle(unchanged.length),
                        style: theme.textTheme.titleMedium,
                      ),
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: unchanged,
                        ),
                      ],
                    ),
                  ),
                if (_needsRisk)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.lg),
                    child: CheckboxListTile(
                      key: diffRiskKey,
                      value: _riskAccepted,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(consentRiskLabel),
                      onChanged: closing
                          ? null
                          : (v) => setState(() => _riskAccepted = v ?? false),
                    ),
                  ),
                const SizedBox(height: GolpoSpacing.lg),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GolpoSpacing.screenPadding,
            GolpoSpacing.md,
            GolpoSpacing.screenPadding,
            GolpoSpacing.screenPadding,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: OutlinedButton(
                  key: diffCancelKey,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: closeSheet,
                  child: const Text(
                    diffCancelLabel,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              const SizedBox(width: GolpoSpacing.lg),
              Expanded(
                child: FilledButton(
                  key: diffUpdateKey,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: _canUpdate ? _accept : null,
                  child: Text(
                    diffUpdateLabel,
                    textAlign: TextAlign.center,
                    semanticsLabel: 'Update ${request.name}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
