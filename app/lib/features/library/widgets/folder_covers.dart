import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/library_tile.dart'
    show libraryTileRadius;
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The picture of the folder [folderId]: the covers of its first children,
/// loaded after the tile is there. It watches them itself, so a cover that
/// arrives builds this picture again and not the tile.
class FolderCovers extends ConsumerWidget {
  const FolderCovers({super.key, required this.folderId, required this.size});

  final String folderId;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = ref.watch(folderCoversProvider(folderId)).value;
    return FolderPicture(
      size: size,
      children: children == null
          ? null
          : [
              for (final child in children)
                switch (child) {
                  LibraryFolder() => const FolderPictureChild.folder(),
                  LibraryBook(:final title, :final coverPath) =>
                    FolderPictureChild.book(
                      title,
                      coverPath == null
                          ? null
                          : ref.watch(coverBytesProvider(coverPath)).value,
                    ),
                },
            ],
    );
  }
}

/// One small picture inside a [FolderPicture].
class FolderPictureChild {
  const FolderPictureChild.book(String this.title, this.imageBytes);

  const FolderPictureChild.folder() : title = null, imageBytes = null;

  /// The title of the book; null for a folder.
  final String? title;
  final Uint8List? imageBytes;
}

/// A square of side [size] with up to four small covers in two columns, a
/// folder symbol for a folder; the large folder symbol when there is nothing
/// in it, and neither while that is not known yet (null).
class FolderPicture extends StatelessWidget {
  const FolderPicture({super.key, required this.size, required this.children});

  final double size;
  final List<FolderPictureChild>? children;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final children = this.children;
    final gap = size * 0.06;
    final cell = size * 0.38;
    const radius = libraryTileRadius * 0.5;
    Widget small(FolderPictureChild child) {
      final title = child.title;
      return title != null
          ? BookCover(
              title: title,
              imageBytes: child.imageBytes,
              size: cell,
              radius: radius,
              small: true,
            )
          : Container(
              width: cell,
              height: cell,
              decoration: BoxDecoration(
                color: palette.raised,
                borderRadius: BorderRadius.circular(radius),
              ),
              child: Icon(
                Icons.folder,
                size: cell * 0.55,
                color: palette.accent,
              ),
            );
    }

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(libraryTileRadius),
        border: Border.all(color: palette.outline),
      ),
      child: switch (children) {
        null => null,
        [] => Icon(Icons.folder, size: size * 0.42, color: palette.accent),
        [final only] => small(only),
        _ => SizedBox(
          width: cell * 2 + gap,
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final child in children.take(folderCoverCount)) small(child),
            ],
          ),
        ),
      },
    );
  }
}
