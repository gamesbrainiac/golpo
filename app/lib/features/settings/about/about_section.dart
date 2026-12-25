import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/about/about_text.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:material_ui/material_ui.dart';

/// The About section: the edition ("Store edition" or "Open edition"), the
/// app version and build number, for the open edition what it adds, and the
/// licences.
///
/// [flavour] defaults to this build's compile-time flavour; tests pass the
/// other one. The open edition line is built only for [Flavour.open], so the
/// store tree holds no text about the open channel.
class AboutSection extends ConsumerWidget {
  const AboutSection({super.key, this.flavour = golpoFlavour});

  final Flavour flavour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(appInfoProvider);
    final theme = Theme.of(context);
    final known = info.buildNumber.isNotEmpty;
    final shown = known
        ? '${info.version} (${info.buildNumber})'
        : info.version;
    final spoken = known
        ? 'Version ${info.version}, build ${info.buildNumber}'
        : 'Version ${info.version}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text('About', style: theme.textTheme.titleMedium),
          ),
        ),
        Semantics(
          container: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                editionName(flavour),
                key: const ValueKey('about-edition'),
              ),
            ),
          ),
        ),
        Semantics(
          label: spoken,
          container: true,
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                const Expanded(child: Text('Version')),
                Flexible(
                  child: Text(shown, key: const ValueKey('app-version')),
                ),
              ],
            ),
          ),
        ),
        if (flavour == Flavour.open)
          Semantics(
            container: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(openEditionLine, key: ValueKey('about-open-line')),
              ),
            ),
          ),
        Semantics(
          button: true,
          label: 'Open-source licences',
          container: true,
          excludeSemantics: true,
          onTap: () => _showLicences(context, info.version),
          child: InkWell(
            key: const ValueKey('licences-row'),
            onTap: () => _showLicences(context, info.version),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: const Row(
                children: [
                  Expanded(child: Text('Open-source licences')),
                  Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showLicences(BuildContext context, String version) {
    showLicensePage(
      context: context,
      applicationName: 'Golpo',
      applicationVersion: version,
    );
  }
}
