import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/about/install_source_providers.dart';
import 'package:golpo/features/settings/about/install_source_text.dart';
import 'package:golpo/features/updates/update_providers.dart';
import 'package:material_ui/material_ui.dart';

/// The open edition's lines of About: where this copy was installed from (when
/// the platform says) and how it updates (add-open-distribution task 1.8).
///
/// Built only by the open edition's [AboutSection]. On Android it asks the
/// installer lookup once; on iOS it asks nothing and shows the AltStore text,
/// the refresh note and the source address; elsewhere it shows nothing.
class OpenInstallSourceLines extends ConsumerWidget {
  const OpenInstallSourceLines({super.key, required this.platform});

  final TargetPlatform platform;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (platform) {
      case TargetPlatform.android:
        final source = ref.watch(installSourceProvider).value;
        final installer = source == null ? null : installerLine(source);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (installer != null)
              _line(installer, const ValueKey('about-install-source')),
            _line(androidUpdatePathLine(), const ValueKey('about-update-path')),
          ],
        );
      case TargetPlatform.iOS:
        final address = altStoreSourceAddress(
          ref.watch(updateReleasesRepoProvider),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _line(iosUpdatePathLine(), const ValueKey('about-update-path')),
            _line(iosRefreshNoteLine(), const ValueKey('about-refresh-note')),
            if (address != null)
              _line(
                altStoreSourceAddressLine(address),
                const ValueKey('about-source-address'),
              ),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  /// An empty text (a store binary asked for the open edition's words by a
  /// test) builds nothing.
  Widget _line(String text, Key key) => text.isEmpty
      ? const SizedBox.shrink()
      : Semantics(
          container: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(text, key: key),
            ),
          ),
        );
}
