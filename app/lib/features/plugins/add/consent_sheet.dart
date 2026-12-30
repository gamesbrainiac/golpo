/// The install consent sheet (task 6.8 of add-plugin-runtime; plugin-management
/// spec, "Pre-install consent summary", "Trust levels", "Update source
/// disclosed").
///
/// Everything shown comes from the host's [ConsentRequest] (built only from a
/// package that passed every check; its text is already bounded and cleaned);
/// the capability, domain and secure-storage wording is the plugin detail
/// screen's, so the two never disagree. Nothing is installed unless the user
/// taps Install: Cancel, the barrier, back, a swipe, the app going to the
/// background and the host's consent timeout all answer decline.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/add/consent_parts.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/update/permission_diff_sheet.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Spec text of the unverified warning.
const consentUnverifiedWarning =
    'Unverified plugin — Golpo cannot confirm who made this';

/// Spec text of the extra warning for an unverified plugin with `account`.
const consentAccountWarning =
    'This plugin will ask for your store password and can use your credits. '
    'Only install it if you trust its author.';

/// The label of the risk acknowledgement.
const consentRiskLabel = 'I understand the risk';

const consentInstallLabel = 'Install';
const consentCancelLabel = 'Cancel';

/// "Golpo will contact https://… to look for updates" (spec, "Update source
/// disclosed"); the address is the host's bounded [ConsentRequest.sourceOrigin].
String consentUpdateCheckLine(String origin) =>
    'Golpo will contact $origin to look for updates. This shows your '
    "device's internet address to that site. You can turn it off for this "
    'plugin later.';

/// Names the repository and the release a package was downloaded from
/// (spec, "Repository with one package"); null for other sources.
String? consentRepositoryLine(ConsentRequest request) {
  if (request.sourceKind != InstallSourceKind.repo) return null;
  const prefix = 'https://github.com/';
  final origin = request.sourceOrigin;
  final name = origin.startsWith(prefix)
      ? origin.substring(prefix.length)
      : origin;
  final release = request.sourceRelease;
  return release == null
      ? 'From the repository $name'
      : 'From the repository $name, release $release';
}

/// Whether [uri] is a link to a `manifest.json` (its last path segment, the
/// query string and fragment ignored; the file name is matched without regard
/// to case).
bool isManifestLink(Uri uri) =>
    uri.pathSegments.isNotEmpty &&
    uri.pathSegments.last.toLowerCase() == 'manifest.json';

/// Names the manifest link a plugin was downloaded from (spec, "Update source
/// is the manifest link"); null for other sources. The host's source origin is
/// the link without its query string, so a manifest link ends in `manifest.json`.
String? consentManifestLine(ConsentRequest request) {
  if (request.sourceKind != InstallSourceKind.url) return null;
  final uri = Uri.tryParse(request.sourceOrigin);
  if (uri == null || !isManifestLink(uri)) return null;
  return 'From the manifest link ${request.sourceOrigin}';
}

String consentSettingsLine(int count) =>
    count == 1 ? 'Has 1 setting' : 'Has $count settings';

/// Keys of the sheet's parts.
const consentSheetKey = ValueKey('consent-sheet');
const consentWarningKey = ValueKey('consent-warning');
const consentAccountWarningKey = ValueKey('consent-account-warning');
const consentRiskKey = ValueKey('consent-risk');
const consentInstallKey = ValueKey('consent-install');
const consentCancelKey = ValueKey('consent-cancel');
const consentRepositoryKey = ValueKey('consent-repository');
const consentManifestKey = ValueKey('consent-manifest');

/// Smallest touch target (spec: 44 pt; the app's Android minimum is 48 dp, so
/// 48 covers both).
const double _minTarget = 48;

/// How long Install stays disabled after the sheet appears, as on the other
/// host-owned sheets: a tap meant for what was under the finger as the sheet
/// slid in cannot install.
const Duration consentArmDelay = Duration(milliseconds: 600);

/// The consent hook the app gives the host: shows [ConsentSheet] (or, for an
/// update that needs only the permission changes approved, the
/// [PermissionDiffSheet]) on the root
/// navigator and answers [ConsentDecision.accept] only after a tap on
/// Install. Without a mounted navigator, or while a sheet is already open,
/// it declines.
class ConsentSheetController {
  ConsentSheetController({
    required this.navigatorKey,
    this.armDelay = consentArmDelay,
    this.timeout = installConsentTimeout,
    this.showProgressSync = progressSyncAvailable,
  });

  final GlobalKey<NavigatorState>? Function() navigatorKey;
  final Duration armDelay;

  /// Whether the sheets list progress sync (see `progress_sync_visibility`).
  final bool showProgressSync;

  /// When the host gives up waiting; the sheet closes then as well.
  final Duration timeout;

  bool _showing = false;

  Future<ConsentDecision> present(ConsentRequest request) async {
    final context = navigatorKey()?.currentContext;
    if (context == null || !context.mounted || _showing) {
      return ConsentDecision.decline;
    }
    _showing = true;
    var accepted = false;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => request.update?.fullConsent == false
            ? PermissionDiffSheet(
                request: request,
                armDelay: armDelay,
                closeAfter: timeout,
                showProgressSync: showProgressSync,
                onAccept: () => accepted = true,
              )
            : ConsentSheet(
                request: request,
                armDelay: armDelay,
                closeAfter: timeout,
                showProgressSync: showProgressSync,
                onAccept: () => accepted = true,
              ),
      );
    } finally {
      _showing = false;
    }
    return accepted ? ConsentDecision.accept : ConsentDecision.decline;
  }
}

/// The hook over the root navigator. Overridden in tests.
final consentSheetControllerProvider = Provider<ConsentSheetController>(
  (ref) => ConsentSheetController(
    navigatorKey: () => ref.read(rootNavigatorKeyProvider),
    showProgressSync: ref.read(progressSyncShownProvider),
  ),
);

/// The consent sheet for [request]. It only reports the choice: [onAccept]
/// runs once, from Install, just before the sheet pops.
class ConsentSheet extends StatefulWidget {
  const ConsentSheet({
    super.key,
    required this.request,
    required this.onAccept,
    this.armDelay = consentArmDelay,
    this.closeAfter,
    this.showProgressSync = progressSyncAvailable,
  });

  final ConsentRequest request;
  final VoidCallback onAccept;
  final Duration armDelay;

  /// Closes the sheet (declining) after this long, when set.
  final Duration? closeAfter;

  /// Whether progress sync is listed (see `progress_sync_visibility`).
  final bool showProgressSync;

  @override
  State<ConsentSheet> createState() => _ConsentSheetState();
}

class _ConsentSheetState extends State<ConsentSheet>
    with WidgetsBindingObserver, ConsentGuard<ConsentSheet> {
  bool _riskAccepted = false;

  ConsentRequest get _request => widget.request;

  /// The declared capabilities the sheet lists, in the request's order.
  List<PluginCapability> get shownCapabilities => [
    for (final c in widget.request.capabilities)
      if (isCapabilityShown(c, progressSyncShown: widget.showProgressSync)) c,
  ];

  @override
  Duration get guardArmDelay => widget.armDelay;

  @override
  Duration? get guardCloseAfter => widget.closeAfter;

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

  bool get _canInstall =>
      armed &&
      !closing &&
      (!_request.requiresRiskAcknowledgement || _riskAccepted);

  void _install() {
    if (!_canInstall) return;
    closing = true;
    widget.onAccept();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final request = _request;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: palette.muted);
    final trust = switch (request.trust) {
      TrustLevel.firstParty => PluginTrust.firstParty,
      TrustLevel.unverified => PluginTrust.unverified,
    };
    final sameAuthor = request.update?.fullConsent ?? false;

    Widget heading(String text) => ConsentHeading(text);

    Widget line(String text, {IconData icon = Icons.check, Key? key}) =>
        ConsentLine(text, icon: icon, key: key);

    Widget warning(String text, {Key? key}) => ConsentWarning(text, key: key);

    final anyWebsite = request.networkDomains.contains(anyHostPermission);
    final domains = namedDomains(request.networkDomains);
    return Column(
      key: consentSheetKey,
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
                    'Install ${request.name}?',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (request.isUnverified)
                  warning(consentUnverifiedWarning, key: consentWarningKey),
                if (request.showsAccountWarning)
                  warning(consentAccountWarning, key: consentAccountWarningKey),
                if (sameAuthor) warning(UpdateConsentDetails.sameAuthorWarning),
                if (request.update?.anyWebsite == AnyWebsiteAfterUpdate.ends)
                  const ConsentLine(
                    allowAnyWebsiteEndsLine,
                    icon: Icons.public_off,
                  ),
                const SizedBox(height: GolpoSpacing.lg),
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${request.name} ${request.version}',
                        style: theme.textTheme.titleMedium,
                      ),
                      Text('By ${request.authorName}', style: muted),
                      Text(trustBadgeLabel(trust), style: muted),
                      if (consentRepositoryLine(request) case final line?)
                        Text(line, key: consentRepositoryKey, style: muted),
                      if (consentManifestLine(request) case final line?)
                        Text(line, key: consentManifestKey, style: muted),
                    ],
                  ),
                ),
                if (request.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.md),
                    child: Text(request.description),
                  ),
                heading(accessHeading),
                if (anyWebsite)
                  ConsentWarning(
                    anyWebsiteLine,
                    key: consentAnyWebsiteKey,
                    detail: anyWebsiteExplanation(
                      keys: consentHoldsKeys(request),
                    ),
                  ),
                if (request.capabilities.isEmpty)
                  line(noCapabilitiesLine)
                else if (shownCapabilities.isEmpty)
                  line(noFeaturesYetLine),
                for (final capability in shownCapabilities)
                  line(capabilityAccessLine(capability)),
                if (request.networkDomains.isEmpty)
                  line(noNetworkAccessLine, icon: Icons.public_off)
                else if (domains.isNotEmpty) ...[
                  heading(networkHeading),
                  for (final domain in domains)
                    line(
                      isWildcardDomain(domain)
                          ? '$domain. ${wildcardExplanation(domain)}'
                          : domain,
                      icon: Icons.public,
                    ),
                ],
                ConsentKeys(
                  request.secretSettingLabels,
                  anyWebsite: anyWebsite,
                ),
                if (request.signInDomains.isNotEmpty ||
                    request.usesSecureStorage ||
                    request.settingsCount > 0)
                  heading('Also'),
                for (final domain in request.signInDomains)
                  line(signInDomainLine(domain), icon: Icons.login),
                if (request.usesSecureStorage)
                  line(secureStorageLine, icon: Icons.lock_outline),
                if (request.settingsCount > 0)
                  line(
                    consentSettingsLine(request.settingsCount),
                    icon: Icons.tune,
                  ),
                if (request.disclosesUpdateChecks)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.lg),
                    child: Text(
                      consentUpdateCheckLine(request.sourceOrigin),
                      style: muted,
                    ),
                  ),
                if (request.requiresRiskAcknowledgement)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.lg),
                    child: CheckboxListTile(
                      key: consentRiskKey,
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
                  key: consentCancelKey,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: closeSheet,
                  child: const Text(
                    consentCancelLabel,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              const SizedBox(width: GolpoSpacing.lg),
              Expanded(
                child: FilledButton(
                  key: consentInstallKey,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                  ),
                  onPressed: _canInstall ? _install : null,
                  child: Text(
                    consentInstallLabel,
                    textAlign: TextAlign.center,
                    semanticsLabel: 'Install ${request.name}',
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
