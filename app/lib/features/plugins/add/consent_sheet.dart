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
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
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

String consentSettingsLine(int count) =>
    count == 1 ? 'Has 1 setting' : 'Has $count settings';

/// Keys of the sheet's parts.
const consentSheetKey = ValueKey('consent-sheet');
const consentWarningKey = ValueKey('consent-warning');
const consentAccountWarningKey = ValueKey('consent-account-warning');
const consentRiskKey = ValueKey('consent-risk');
const consentInstallKey = ValueKey('consent-install');
const consentCancelKey = ValueKey('consent-cancel');

/// Smallest touch target (spec: 44 pt; the app's Android minimum is 48 dp, so
/// 48 covers both).
const double _minTarget = 48;

/// How long Install stays disabled after the sheet appears, as on the other
/// host-owned sheets: a tap meant for what was under the finger as the sheet
/// slid in cannot install.
const Duration consentArmDelay = Duration(milliseconds: 600);

/// The consent hook the app gives the host: shows [ConsentSheet] on the root
/// navigator and answers [ConsentDecision.accept] only after a tap on
/// Install. Without a mounted navigator, or while a sheet is already open,
/// it declines.
class ConsentSheetController {
  ConsentSheetController({
    required this.navigatorKey,
    this.armDelay = consentArmDelay,
    this.timeout = installConsentTimeout,
  });

  final GlobalKey<NavigatorState>? Function() navigatorKey;
  final Duration armDelay;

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
        builder: (_) => ConsentSheet(
          request: request,
          armDelay: armDelay,
          closeAfter: timeout,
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
  });

  final ConsentRequest request;
  final VoidCallback onAccept;
  final Duration armDelay;

  /// Closes the sheet (declining) after this long, when set.
  final Duration? closeAfter;

  @override
  State<ConsentSheet> createState() => _ConsentSheetState();
}

class _ConsentSheetState extends State<ConsentSheet>
    with WidgetsBindingObserver {
  Timer? _arm;
  Timer? _expire;
  bool _armed = false;
  bool _closing = false;
  bool _riskAccepted = false;

  ConsentRequest get _request => widget.request;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.armDelay <= Duration.zero) {
      _armed = true;
    } else {
      _arm = Timer(widget.armDelay, () {
        if (mounted) setState(() => _armed = true);
      });
    }
    final expire = widget.closeAfter;
    if (expire != null) _expire = Timer(expire, _close);
  }

  @override
  void dispose() {
    _arm?.cancel();
    _expire?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _close();
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
        break;
    }
  }

  bool get _canInstall =>
      _armed &&
      !_closing &&
      (!_request.requiresRiskAcknowledgement || _riskAccepted);

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  void _install() {
    if (!_canInstall) return;
    _closing = true;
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

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(
        top: GolpoSpacing.xl,
        bottom: GolpoSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleMedium),
      ),
    );

    Widget line(String text, {IconData icon = Icons.check, Key? key}) =>
        Padding(
          padding: const EdgeInsets.only(top: GolpoSpacing.sm),
          child: MergeSemantics(
            key: key,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(icon, size: 18, color: palette.muted),
                  ),
                ),
                const SizedBox(width: GolpoSpacing.md),
                Expanded(child: Text(text)),
              ],
            ),
          ),
        );

    Widget warning(String text, {Key? key}) => Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.md),
      child: MergeSemantics(
        key: key,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: palette.danger, width: 2),
            borderRadius: BorderRadius.circular(GolpoSpacing.lg),
          ),
          child: Padding(
            padding: const EdgeInsets.all(GolpoSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.warning_amber, color: palette.danger),
                ),
                const SizedBox(width: GolpoSpacing.md),
                Expanded(
                  child: Text(
                    text,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: palette.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final domains = request.networkDomains;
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
                    ],
                  ),
                ),
                if (request.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: GolpoSpacing.md),
                    child: Text(request.description),
                  ),
                heading(accessHeading),
                if (request.capabilities.isEmpty) line(noCapabilitiesLine),
                for (final capability in request.capabilities)
                  line(capabilityAccessLine(capability)),
                if (domains.isEmpty)
                  line(noNetworkAccessLine, icon: Icons.public_off)
                else ...[
                  heading(networkHeading),
                  for (final domain in domains)
                    line(
                      isWildcardDomain(domain)
                          ? '$domain. ${wildcardExplanation(domain)}'
                          : domain,
                      icon: Icons.public,
                    ),
                ],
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
                      onChanged: _closing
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
                  onPressed: _close,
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
