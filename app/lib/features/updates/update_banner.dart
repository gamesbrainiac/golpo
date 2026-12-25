import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/updates/update_check_state.dart';
import 'package:golpo/features/updates/update_controller.dart';
import 'package:golpo/features/updates/update_download.dart';
import 'package:golpo/features/updates/update_text.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the banner, for tests.
const updateBannerKey = ValueKey('update-banner');
const updateBannerDownloadKey = ValueKey('update-banner-download');
const updateBannerDismissKey = ValueKey('update-banner-dismiss');

/// Smallest target: 48 dp, the Android rule the app's rows follow (the
/// iOS 44 pt minimum is met too).
const double _minTarget = 48;

/// The banner that announces a newer version (open edition only; the shell
/// builds it only behind `updateChecksCompiledIn`). It sits above the mini
/// player, never covers the content, and can be dismissed for that version.
/// It is empty unless a newer stable release is known and the "Check for
/// updates" switch is on.
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(updateControllerProvider).value;
    final update = status?.available;
    if (status == null || update == null || !status.bannerVisible) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final summary = notesSummary(update.notes);
    final controller = ref.read(updateControllerProvider.notifier);
    return SafeArea(
      top: false,
      left: false,
      right: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: RepaintBoundary(
          key: updateBannerKey,
          child: Material(
            color: theme.colorScheme.surfaceContainerHighest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 12,
                top: 4,
                bottom: 4,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      label: updateBannerSemantics(update.version, summary),
                      excludeSemantics: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              updateAvailableTitle(update.version),
                              style: theme.textTheme.titleSmall,
                            ),
                            if (summary.isNotEmpty)
                              Text(
                                summary,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: updateDownloadSemantics(update.version),
                    excludeSemantics: true,
                    onTap: () =>
                        unawaited(downloadUpdate(context, controller, update)),
                    child: TextButton(
                      key: updateBannerDownloadKey,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(_minTarget, _minTarget),
                      ),
                      onPressed: () => unawaited(
                        downloadUpdate(context, controller, update),
                      ),
                      child: const Text(updateDownloadLabel),
                    ),
                  ),
                  IconButton(
                    key: updateBannerDismissKey,
                    tooltip: updateDismissLabel,
                    constraints: const BoxConstraints(
                      minWidth: _minTarget,
                      minHeight: _minTarget,
                    ),
                    onPressed: () =>
                        unawaited(controller.dismiss(update.version)),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Runs the Download action and says so when the browser did not take it.
Future<void> downloadUpdate(
  BuildContext context,
  UpdateController controller,
  UpdateAvailable update,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final opened = await controller.download(update);
  if (!opened) {
    messenger?.showSnackBar(
      const SnackBar(content: Text(updateDownloadFailed)),
    );
  }
}
