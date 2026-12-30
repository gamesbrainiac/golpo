import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_row.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/progress_sync_visibility.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the access section's parts, for tests.
const accessSectionKey = ValueKey('plugin-access');
const accessAnyWebsiteKey = ValueKey('plugin-access-any-website');
const accessNoNetworkKey = ValueKey('plugin-access-no-network');
const accessSecureStorageKey = ValueKey('plugin-access-secure-storage');

/// Key of the network domain line [domain].
ValueKey<String> accessDomainKey(String domain) =>
    ValueKey('plugin-access-domain-$domain');

/// Key of the sign-in domain line [domain].
ValueKey<String> accessSignInDomainKey(String domain) =>
    ValueKey('plugin-access-sign-in-$domain');

/// "What this plugin can access": what each capability does (in the order of
/// the chips), whether it may contact any website, every network domain in full, where it signs in, and whether
/// it keeps tokens in secure storage. Last comes the switch that lets it
/// contact any website, for a plugin that lists its websites. A plugin with no network access says
/// so. Domains are shown exactly as the host validated them (ASCII or
/// punycode) and never cut; a long list simply makes the page longer.
class PluginAccessSection extends ConsumerWidget {
  const PluginAccessSection({super.key, required this.plugin});

  final InstalledPluginView plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final p = plugin;
    final progressSyncShown = ref.watch(progressSyncShownProvider);
    final capabilities = [
      for (final c in orderedCapabilities(p.capabilities))
        if (isCapabilityShown(c, progressSyncShown: progressSyncShown)) c,
    ];
    final muted = theme.textTheme.bodySmall?.copyWith(color: palette.muted);
    final domains = namedDomains(p.networkDomains);

    return DecoratedBox(
      key: accessSectionKey,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GolpoSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (capabilities.isEmpty)
              _Line(
                icon: Icons.info_outline,
                child: Text(
                  p.capabilities.isEmpty
                      ? noCapabilitiesLine
                      : noFeaturesYetLine,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            for (final c in capabilities)
              _Line(
                icon: _capabilityIcon(c),
                child: Text(
                  capabilityAccessLine(c),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            if (p.anyWebsiteByUser ||
                p.networkDomains.contains(anyHostPermission))
              _Line(
                key: accessAnyWebsiteKey,
                icon: Icons.public,
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.anyWebsiteByUser
                            ? anyWebsiteByUserLine
                            : anyWebsiteLine,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        anyWebsiteExplanation(keys: p.holdsKeys),
                        style: muted,
                      ),
                    ],
                  ),
                ),
              ),
            if (p.networkDomains.isEmpty)
              _Line(
                key: accessNoNetworkKey,
                icon: Icons.cloud_off_outlined,
                child: Text(
                  noNetworkAccessLine,
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else if (domains.isNotEmpty)
              _Line(
                icon: Icons.public,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(networkHeading, style: theme.textTheme.bodyMedium),
                    for (final d in domains)
                      Padding(
                        padding: const EdgeInsets.only(top: GolpoSpacing.sm),
                        child: _Domain(
                          key: accessDomainKey(d),
                          domain: d,
                          explanation: isWildcardDomain(d)
                              ? wildcardExplanation(d)
                              : null,
                          mutedStyle: muted,
                        ),
                      ),
                  ],
                ),
              ),
            for (final d in p.signInDomains)
              _Line(
                key: accessSignInDomainKey(d),
                icon: Icons.login,
                child: _DomainText(
                  signInDomainLine(d),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            if (p.usesSecureStorage)
              _Line(
                key: accessSecureStorageKey,
                icon: Icons.lock_outline,
                child: Text(
                  secureStorageLine,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            if (p.offersAnyWebsite) PluginAnyWebsiteRow(plugin: p),
          ],
        ),
      ),
    );
  }
}

IconData _capabilityIcon(PluginCapability c) => switch (c) {
  PluginCapability.search => Icons.search,
  PluginCapability.source => Icons.download_outlined,
  PluginCapability.account => Icons.account_circle_outlined,
  PluginCapability.metadata => Icons.info_outline,
  PluginCapability.progressSync => Icons.sync,
  PluginCapability.texts => Icons.menu_book_outlined,
};

/// An icon and a block of text; the icon is decoration.
class _Line extends StatelessWidget {
  const _Line({super.key, required this.icon, required this.child});

  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 20, color: palette.muted)),
          const SizedBox(width: GolpoSpacing.lg),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// A host name, left to right whatever the app's language, wrapping instead
/// of cutting.
class _DomainText extends StatelessWidget {
  const _DomainText(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Text(text, style: style, softWrap: true),
  );
}

class _Domain extends StatelessWidget {
  const _Domain({
    super.key,
    required this.domain,
    required this.explanation,
    required this.mutedStyle,
  });

  final String domain;
  final String? explanation;
  final TextStyle? mutedStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: explanation == null ? domain : '$domain. $explanation',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DomainText(
            domain,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
          ),
          if (explanation != null) Text(explanation!, style: mutedStyle),
        ],
      ),
    );
  }
}
