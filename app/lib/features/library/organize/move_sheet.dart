import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_modal.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/new_folder_dialog.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the folder picker.
const moveSheetKey = ValueKey('move-sheet');

/// Key of the target for the top level.
const moveRootTargetKey = ValueKey('move-target-root');

/// Key of the entry that makes a new folder.
const moveNewFolderKey = ValueKey('move-new-folder');

/// Key of the picker's Cancel button.
const moveCancelKey = ValueKey('move-cancel');

/// Key of the target for the folder [id].
ValueKey<String> moveTargetKey(String id) => ValueKey('move-target-$id');

/// One folder of the picker's tree.
class MoveTarget {
  const MoveTarget({required this.folder, required this.depth, this.blocked})
    : isNewFolder = false;

  /// A folder that is still to be made and named.
  const MoveTarget.newFolder()
    : folder = null,
      depth = 0,
      blocked = null,
      isNewFolder = true;

  /// Null for the top level.
  final LibraryFolder? folder;

  /// Indent level: 0 for the top level, 1 for its folders, and so on.
  final int depth;

  /// Why the target cannot be chosen, or null when it can.
  final String? blocked;

  /// Whether this is the "New folder" entry and not a place there is.
  final bool isNewFolder;
}

/// The folder tree for moving [item], top level first, children after their
/// parent. The item's current parent is marked by the caller (it is the one
/// whose id equals [LibraryItem.parentId]).
Future<List<MoveTarget>> loadMoveTargets(
  LibraryRepository repo,
  LibraryItem item,
) async {
  final targets = <MoveTarget>[
    MoveTarget(
      folder: null,
      depth: 0,
      blocked: item.parentId == null ? currentLocationText : null,
    ),
  ];
  Future<void> walk(String? parentId, int depth, bool underItem) async {
    for (final child in await repo.listChildren(parentId)) {
      if (child is! LibraryFolder) continue;
      final isItem = child.id == item.id;
      final blocked = isItem
          ? targetIsItselfText
          : underItem
          ? targetInsideItselfText
          : child.id == item.parentId
          ? currentLocationText
          : null;
      targets.add(MoveTarget(folder: child, depth: depth, blocked: blocked));
      await walk(child.id, depth + 1, underItem || isItem);
    }
  }

  await walk(null, 1, false);
  return targets;
}

/// Opens the picker for [item] and moves it into the folder the user picks.
/// A new folder is made on the level [level] (the one the item is shown on).
Future<void> showMoveSheet(
  BuildContext context,
  WidgetRef ref,
  LibraryItem item, {
  required String? level,
}) async {
  final repo = await ref.read(libraryRepositoryProvider.future);
  final targets = await loadMoveTargets(repo, item);
  if (!context.mounted) return;
  final picked = await showImportModal<MoveTarget>(
    context,
    builder: (context) => _MoveSheet(
      title: moveSheetTitle(item.title),
      targets: targets,
      count: 1,
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked.isNewFolder) {
    await moveIntoNamedFolder(context, ref, [item], parentId: level);
    return;
  }
  await moveItemInto(context, ref, item, picked.folder);
}

class _MoveSheet extends StatelessWidget {
  const _MoveSheet({
    required this.title,
    required this.targets,
    required this.count,
  });

  final String title;
  final List<MoveTarget> targets;

  /// How many items are moved.
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;
    return ConstrainedBox(
      key: moveSheetKey,
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                _NewFolderTile(count: count),
                for (final t in targets) _TargetTile(target: t),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TextButton(
                key: moveCancelKey,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(moveCancelText),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The first entry: a folder that does not exist yet. The way to group items
/// without dragging.
class _NewFolderTile extends StatelessWidget {
  const _NewFolderTile({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    void pick() => Navigator.of(context).pop(const MoveTarget.newFolder());
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: '$newFolderText, ${newFolderHintText(count)}',
      onTap: pick,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: GolpoSpacing.md,
          vertical: GolpoSpacing.xs,
        ),
        child: Material(
          color: palette.accent,
          borderRadius: BorderRadius.circular(GolpoRadii.lg),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            key: moveNewFolderKey,
            minTileHeight: 56,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            iconColor: palette.onAccent,
            leading: const Icon(Icons.create_new_folder_outlined),
            title: Text(
              newFolderText,
              style: theme.textTheme.titleSmall?.copyWith(
                color: palette.onAccent,
              ),
            ),
            subtitle: Text(
              newFolderHintText(count),
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.onAccent,
              ),
            ),
            onTap: pick,
          ),
        ),
      ),
    );
  }
}

class _TargetTile extends StatelessWidget {
  const _TargetTile({required this.target});

  final MoveTarget target;

  @override
  Widget build(BuildContext context) {
    final folder = target.folder;
    final name = folder?.title ?? libraryRootText;
    final blocked = target.blocked;
    final current = blocked == currentLocationText;
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      enabled: blocked == null,
      label: blocked == null ? name : '$name, $blocked',
      onTap: blocked == null ? () => _pick(context) : null,
      child: Padding(
        padding: EdgeInsets.only(left: 12.0 * target.depth),
        child: ListTile(
          key: folder == null ? moveRootTargetKey : moveTargetKey(folder.id),
          enabled: blocked == null,
          minTileHeight: 48,
          leading: Icon(
            folder == null
                ? Icons.library_books_outlined
                : Icons.folder_outlined,
          ),
          title: Text(name),
          subtitle: blocked == null ? null : Text(blocked),
          trailing: current ? const Icon(Icons.check) : null,
          onTap: blocked == null ? () => _pick(context) : null,
        ),
      ),
    );
  }

  void _pick(BuildContext context) => Navigator.of(context).pop(target);
}

/// The folder tree for moving all of [items] (siblings): a folder is blocked
/// when it is one of the items or inside one, and "Current location" only
/// when every item is there already.
Future<List<MoveTarget>> loadBulkMoveTargets(
  LibraryRepository repo,
  List<LibraryItem> items,
) async {
  final ids = {for (final i in items) i.id};
  final parents = {for (final i in items) i.parentId};
  final sameParent = parents.length == 1 ? parents.single : null;
  final allHere = parents.length == 1;
  final targets = <MoveTarget>[
    MoveTarget(
      folder: null,
      depth: 0,
      blocked: allHere && sameParent == null ? currentLocationText : null,
    ),
  ];
  Future<void> walk(String? parentId, int depth, bool underItem) async {
    for (final child in await repo.listChildren(parentId)) {
      if (child is! LibraryFolder) continue;
      final isItem = ids.contains(child.id);
      final blocked = isItem
          ? targetIsItselfText
          : underItem
          ? targetInsideItselfText
          : allHere && child.id == sameParent
          ? currentLocationText
          : null;
      targets.add(MoveTarget(folder: child, depth: depth, blocked: blocked));
      await walk(child.id, depth + 1, underItem || isItem);
    }
  }

  await walk(null, 1, false);
  return targets;
}

/// Opens the folder picker for several items; null when cancelled.
Future<MoveTarget?> pickBulkMoveTarget(
  BuildContext context,
  WidgetRef ref,
  List<LibraryItem> items,
) async {
  final repo = await ref.read(libraryRepositoryProvider.future);
  final targets = await loadBulkMoveTargets(repo, items);
  if (!context.mounted) return null;
  return showImportModal<MoveTarget>(
    context,
    builder: (context) => _MoveSheet(
      title: items.length == 1
          ? moveSheetTitle(items.single.title)
          : 'Move ${items.length} items to',
      targets: targets,
      count: items.length,
    ),
  );
}
