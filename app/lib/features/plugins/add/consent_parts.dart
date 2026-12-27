/// The pieces the install consent sheet and the update permission-diff sheet
/// share (tasks 6.8 and 6.9 of add-plugin-runtime): the text lines, the
/// warning box, and the "armed, closes on background or timeout" behaviour,
/// so the two sheets never differ in how they ask for a decision.
library;

import 'dart:async';

import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// A section heading, announced as a heading.
class ConsentHeading extends StatelessWidget {
  const ConsentHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: GolpoSpacing.xl,
      bottom: GolpoSpacing.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

/// One icon-and-text line, a single semantics node.
class ConsentLine extends StatelessWidget {
  const ConsentLine(this.text, {super.key, this.icon = Icons.check});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.sm),
      child: MergeSemantics(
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
  }
}

/// Heading of the list of keys a plugin asks the user to enter (spec, "Consent
/// and removal cover secret settings").
const consentKeysHeading = 'Keys you can enter';

/// Spec text under the keys: where the values go.
const consentKeysStorageLine =
    "Stored in this device's keychain. Sent only by the plugin, to the hosts "
    'listed above.';

/// The same for a plugin that may contact any website: there is no list.
const consentKeysAnyWebsiteLine =
    "Stored in this device's keychain. Sent only by the plugin, which can "
    'contact any website.';

/// Key of the keys section (heading, labels and storage line).
const consentKeysKey = ValueKey('consent-keys');

/// The "Keys you can enter" section for the secret settings' [labels]: a
/// heading, one plain-text line per label, and the storage line. Builds
/// nothing when the plugin declares no secret setting, so no section appears.
class ConsentKeys extends StatelessWidget {
  const ConsentKeys(this.labels, {super.key, required this.anyWebsite});

  /// The labels of the secret settings, in manifest order.
  final List<String> labels;

  /// Whether the plugin may contact any website (`*`).
  final bool anyWebsite;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return KeyedSubtree(
      key: consentKeysKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ConsentHeading(consentKeysHeading),
          for (final label in labels) ConsentLine(label, icon: Icons.key),
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.sm),
            child: Text(
              anyWebsite ? consentKeysAnyWebsiteLine : consentKeysStorageLine,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// A bordered warning, a single semantics node.
class ConsentWarning extends StatelessWidget {
  const ConsentWarning(this.text, {super.key, this.detail});

  final String text;

  /// What [text] means, below it in the ordinary text style.
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.md),
      child: MergeSemantics(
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: palette.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (detail case final detail?)
                        Text(detail, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Key of the any-website warning on both consent sheets.
const consentAnyWebsiteKey = ValueKey('consent-any-website');

/// Whether the plugin of [request] may hold keys the user enters: it has
/// secret settings or secure storage.
bool consentHoldsKeys(ConsentRequest request) =>
    request.secretSettingLabels.isNotEmpty || request.usesSecureStorage;

/// The behaviour of a host-owned decision sheet: the accept button stays
/// disabled for [guardArmDelay] after the sheet appears, and the sheet
/// closes (declining) when the app goes to the background and after
/// [guardCloseAfter].
mixin ConsentGuard<T extends StatefulWidget> on State<T>
    implements WidgetsBindingObserver {
  Timer? _arm;
  Timer? _expire;

  /// The accept button may be pressed (the arm delay has passed).
  bool armed = false;

  /// The sheet is closing; nothing else may be pressed.
  bool closing = false;

  Duration get guardArmDelay;
  Duration? get guardCloseAfter;

  /// Call from `initState`, after `super.initState()`.
  void startConsentGuard() {
    WidgetsBinding.instance.addObserver(this);
    if (guardArmDelay <= Duration.zero) {
      armed = true;
    } else {
      _arm = Timer(guardArmDelay, () {
        if (mounted) setState(() => armed = true);
      });
    }
    final expire = guardCloseAfter;
    if (expire != null) _expire = Timer(expire, closeSheet);
  }

  /// Call from `dispose`, before `super.dispose()`.
  void stopConsentGuard() {
    _arm?.cancel();
    _expire?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        closeSheet();
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
        break;
    }
  }

  /// Closes the sheet as a decline, once.
  void closeSheet() {
    if (closing || !mounted) return;
    closing = true;
    Navigator.of(context).pop();
  }
}
