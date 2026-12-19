import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/import/watched_folder_hook.dart';
import 'package:golpo/features/settings/watched_folder_controller.dart';
import 'package:golpo/features/settings/watched_folder_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the section, for tests.
const watchedFolderNameKey = ValueKey('watched-folder-name');
const watchedFolderChooseKey = ValueKey('watched-folder-choose');
const watchedFolderChangeKey = ValueKey('watched-folder-change');
const watchedFolderRemoveKey = ValueKey('watched-folder-remove');
const watchedFolderRevokedKey = ValueKey('watched-folder-revoked');
const watchedFolderMessageKey = ValueKey('watched-folder-message');

/// Smallest target on Android (the stricter of 44 pt and 48 dp).
const double _minTarget = 48;

/// The Settings section for the Android watched folder: the chosen folder's
/// name or "no folder chosen", and the actions to choose, change or remove
/// it. Shown on Android only; iOS watches the app Documents folder and has
/// nothing to choose.
class WatchedFolderSection extends ConsumerStatefulWidget {
  const WatchedFolderSection({super.key});

  @override
  ConsumerState<WatchedFolderSection> createState() =>
      _WatchedFolderSectionState();
}

class _WatchedFolderSectionState extends ConsumerState<WatchedFolderSection> {
  String? _message;

  Future<void> _choose() async {
    final result = await ref.read(watchedFolderTreeProvider.notifier).choose();
    if (!mounted) return;
    setState(() {
      _message = result == WatchedFolderChoice.failed
          ? watchedFolderPickFailed
          : null;
    });
  }

  Future<void> _remove() async {
    await ref.read(watchedFolderTreeProvider.notifier).remove();
    if (mounted) setState(() => _message = null);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(watchedFolderPlatformProvider) !=
        WatchedFolderPlatform.android) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final tree = ref.watch(watchedFolderTreeProvider).value;
    final name = tree == null ? null : treeDisplayName(tree);
    final revoked =
        tree != null &&
        ref.watch(watchedFolderStatusProvider).value ==
            WatchedFolderStatus.unavailable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(
              watchedFolderHeading,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        Text(watchedFolderExplanation, style: theme.textTheme.bodySmall),
        Semantics(
          label: watchedFolderSpoken(name, revoked: revoked),
          container: true,
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                name ?? watchedFolderNoneChosen,
                key: watchedFolderNameKey,
              ),
            ),
          ),
        ),
        if (revoked)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              watchedFolderRevoked,
              key: watchedFolderRevokedKey,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        if (_message != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _message!,
              key: watchedFolderMessageKey,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        if (tree == null)
          _action(watchedFolderChooseKey, watchedFolderChoose, _choose)
        else ...[
          _action(
            revoked ? watchedFolderChooseKey : watchedFolderChangeKey,
            revoked ? watchedFolderChooseAgain : watchedFolderChange,
            _choose,
          ),
          _action(watchedFolderRemoveKey, watchedFolderRemove, _remove),
        ],
      ],
    );
  }

  Widget _action(Key key, String label, Future<void> Function() onTap) {
    return Semantics(
      button: true,
      label: label,
      container: true,
      excludeSemantics: true,
      onTap: () => unawaited(onTap()),
      child: InkWell(
        key: key,
        onTap: () => unawaited(onTap()),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(label),
          ),
        ),
      ),
    );
  }
}
