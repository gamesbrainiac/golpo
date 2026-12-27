import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/delete_book.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/linked_file_picker.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the dialog that shows the copy of a relocated file.
const relocateProgressKey = ValueKey('relocate-progress');

/// Key of the progress dialog's Cancel action.
const relocateCancelKey = ValueKey('relocate-cancel');

/// Key of the "Getting ready" dialog shown from the moment the picker closes
/// until the picked documents are linked.
const relocateReadyKey = ValueKey('relocate-ready');

/// Key of that dialog's Cancel action.
const relocateReadyCancelKey = ValueKey('relocate-ready-cancel');

/// Key of the dialog that asks whether a differing file should be used.
const relocateConfirmKey = ValueKey('relocate-confirm');

/// Key of that dialog's "Use this file" action.
const relocateConfirmUseKey = ValueKey('relocate-confirm-use');

/// Key of that dialog's Cancel action.
const relocateConfirmCancelKey = ValueKey('relocate-confirm-cancel');

/// Key of the snack bar that reports how a relocation ended.
const relocateResultKey = ValueKey('relocate-result');

/// What copies relocated files: the isolate engine in the app, replaced in
/// tests (real file I/O never completes inside `testWidgets`).
final relocateCopyEngineProvider = Provider<CopyEngine>(
  (ref) => const IsolateCopyEngine(),
);

/// Reads the tags of picked files (the duration, for the plausibility
/// check): on a short-lived isolate in the app, replaced in tests.
final relocateMetadataReaderProvider = Provider<MetadataReader>(
  (ref) => const IsolateMetadataReader(TagMetadataReader()),
);

/// Reads the picked documents of a linked book (the duration, for the
/// plausibility check): through their descriptors in the app, replaced in
/// tests.
final relocateLinkedReaderProvider = Provider<LinkedDocumentReader>(
  (ref) => const FdLinkedDocumentReader(),
);

/// The core relocator over the open library, the storage root and the
/// availability tracker (re-checked after a relocation so the row updates).
final libraryRelocatorProvider = FutureProvider<LibraryRelocator>((ref) async {
  return LibraryRelocator(
    repository: await ref.watch(libraryRepositoryProvider.future),
    resolver: await ref.watch(storageResolverProvider.future),
    fileSystem: ref.watch(libraryFileSystemProvider),
    copyEngine: ref.watch(relocateCopyEngineProvider),
    metadataReader: ref.watch(relocateMetadataReaderProvider),
    availability: await ref.watch(libraryAvailabilityProvider.future),
    documents: ref.watch(documentAccessProvider),
    linkedReader: ref.watch(relocateLinkedReaderProvider),
  );
});

/// Lets the user pick the files of [book] again and copies them back into
/// place (add-library, "Relocate the file"): the system picker (several
/// files at once for a multi-file book), a progress dialog with Cancel, a
/// question when a pick looks like a different file, and a message saying
/// what happened. The book keeps its progress, bookmarks and metadata; only
/// the missing files come back. Cancelling the picker changes nothing.
///
/// [context] must belong to a widget that stays mounted (the row).
Future<void> locateMissingFiles(
  BuildContext context,
  WidgetRef ref,
  LibraryBook book,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final closeColor = Theme.of(context).colorScheme.onInverseSurface;
  void say(String message) {
    messenger?.showSnackBar(
      SnackBar(
        key: relocateResultKey,
        content: Text(message),
        duration: const Duration(seconds: 10),
        showCloseIcon: true,
        closeIconColor: closeColor,
      ),
    );
  }

  if (book.isLinked) {
    await _locateLinked(context, ref, book, say);
    return;
  }

  final PickedFiles? picked;
  try {
    picked = await ref.read(copyingFilePickerGatewayProvider).pickFiles();
  } on Object {
    say('Could not open the file picker.');
    return;
  }
  if (picked == null || !context.mounted) {
    await picked?.release();
    return;
  }
  try {
    final relocator = await ref.read(libraryRelocatorProvider.future);
    var relocated = 0;
    var cancelled = false;
    final problems = <RelocateItem>[];
    var sources = picked.paths;
    var confirmed = <String>{};
    while (true) {
      if (!context.mounted) return;
      final report = await _runWithProgress(
        context,
        relocator,
        book,
        sources,
        confirmed,
      );
      if (!report.bookFound) return;
      relocated += report.relocatedCount;
      problems.addAll(report.problems);
      if (report.wasCancelled) {
        cancelled = true;
        break;
      }
      final ask = report.needingConfirmation;
      if (ask.isEmpty || !context.mounted) break;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (_) => _ConfirmDialog(title: book.title, items: ask),
      );
      if (accepted != true) break;
      sources = [for (final i in ask) i.sourcePath];
      confirmed = {...sources};
    }
    final still = await _stillMissing(ref, book.id);
    say(_summary(book.title, relocated, cancelled, problems, still));
  } on Object {
    say('Could not copy the file for "${book.title}". Nothing was changed.');
  } finally {
    await picked.release();
  }
}

/// "Find the file" for a linked book (add-library design L7): the linking
/// picker (files, or the folder again for a folder book), then the documents
/// are linked in place of the missing ones. Nothing is copied, so there is no
/// progress dialog; the old grants that no part uses any more are released.
Future<void> _locateLinked(
  BuildContext context,
  WidgetRef ref,
  LibraryBook book,
  void Function(String message) say,
) async {
  final picker = ref.read(linkedFilePickerProvider);
  final navigator = Navigator.of(context, rootNavigator: true);
  final repository = await ref.read(libraryRepositoryProvider.future);
  final details = await repository.getBook(book.id);
  if (details == null) return;
  // A folder book holds its parts under one tree grant.
  final folderBook = details.files.any(
    (f) => f.link != null && f.link!.grantUri != f.link!.documentUri,
  );
  List<String>? documentUris;
  String? treeUri;
  // "Getting ready" is on screen from the moment the system picker closes
  // (the grant check and the first read follow), not only once they are done.
  var cancelled = false;
  var readyShown = false;
  void hideReady() {
    if (!readyShown) return;
    readyShown = false;
    navigator.pop();
  }

  void showReady() {
    if (readyShown || !context.mounted) return;
    readyShown = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ReadyDialog(
          title: book.title,
          onCancel: () {
            cancelled = true;
            hideReady();
          },
        ),
      ),
    );
  }

  try {
    if (folderBook) {
      treeUri = await picker.pickTree(onPicked: showReady);
      if (treeUri == null) return;
    } else {
      documentUris = await picker.pickDocuments(onPicked: showReady);
      if (documentUris == null || documentUris.isEmpty) return;
    }
  } on Object {
    hideReady();
    say('Could not open the file picker.');
    return;
  }
  final picked = [...?documentUris, ?treeUri];
  try {
    if (cancelled) return;
    final relocator = await ref.read(libraryRelocatorProvider.future);
    var relocated = 0;
    final problems = <RelocateItem>[];
    var uris = documentUris ?? const <String>[];
    var confirmed = <String>{};
    while (true) {
      if (cancelled) return;
      final report = await relocator.relocateLinked(
        bookId: book.id,
        documentUris: uris,
        treeUri: treeUri,
        confirmed: confirmed,
      );
      hideReady();
      if (cancelled) return;
      if (!report.bookFound) return;
      relocated += report.relocatedCount;
      problems.addAll(report.problems);
      final ask = report.needingConfirmation;
      if (ask.isEmpty || !context.mounted) break;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (_) => _ConfirmDialog(title: book.title, items: ask),
      );
      if (accepted != true) break;
      uris = [for (final i in ask) i.sourcePath];
      confirmed = {...uris};
    }
    final still = await _stillMissing(ref, book.id);
    say(_summary(book.title, relocated, false, problems, still, linked: true));
  } on Object {
    say('Could not link the file for "${book.title}". Nothing was changed.');
  } finally {
    hideReady();
    // The picker took a grant for each pick; one no part uses is given back.
    await GrantReleaser(
      repository,
      ref.read(documentAccessProvider),
    ).releaseUnused(picked);
  }
}

Future<bool> _stillMissing(WidgetRef ref, String bookId) async {
  try {
    final availability = await ref.read(libraryAvailabilityProvider.future);
    return availability.availabilityOf(bookId)?.isAvailable == false;
  } on Object {
    return false;
  }
}

/// The message for the outcome of a relocation.
String _summary(
  String title,
  int relocated,
  bool cancelled,
  List<RelocateItem> problems,
  bool stillMissing, {
  bool linked = false,
}) {
  final parts = <String>[];
  if (relocated > 0) {
    parts.add(
      relocated == 1
          ? 'Reconnected "$title".'
          : 'Reconnected $relocated files of "$title".',
    );
  }
  if (cancelled) parts.add('Cancelled.');
  for (final item in problems) {
    parts.add(switch (item.outcome) {
      RelocateRejected(:final reason) => '"${item.fileName}": ${reason.label}.',
      RelocateFailed() when linked => '"${item.fileName}" could not be linked.',
      RelocateFailed(:final reason) =>
        reason == RejectionReason.storageFull
            ? 'Not enough storage to copy "${item.fileName}".'
            : '"${item.fileName}" could not be copied.',
      _ => '"${item.fileName}" does not match a missing file of this book.',
    });
  }
  if (relocated == 0 && !cancelled && problems.isEmpty) {
    parts.add('Nothing was changed.');
  }
  if (relocated > 0 && stillMissing) parts.add('Some files are still missing.');
  return parts.join(' ');
}

Future<RelocateReport> _runWithProgress(
  BuildContext context,
  LibraryRelocator relocator,
  LibraryBook book,
  List<String> sources,
  Set<String> confirmed,
) async {
  final token = ImportCancelToken();
  final progress = ValueNotifier<RelocateProgress?>(null);
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProgressDialog(
        title: book.title,
        progress: progress,
        onCancel: token.cancel,
      ),
    ),
  );
  try {
    return await relocator.relocate(
      bookId: book.id,
      sources: sources,
      confirmed: confirmed,
      cancelToken: token,
      onProgress: (p) => progress.value = p,
    );
  } finally {
    navigator.pop();
    progress.dispose();
  }
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({
    required this.title,
    required this.progress,
    required this.onCancel,
  });

  final String title;
  final ValueNotifier<RelocateProgress?> progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: relocateProgressKey,
      scrollable: true,
      title: Semantics(header: true, child: Text('Copying for "$title"')),
      content: ValueListenableBuilder<RelocateProgress?>(
        valueListenable: progress,
        builder: (context, value, _) {
          final fraction = value == null || value.bytesTotal == 0
              ? null
              : (value.bytesDone / value.bytesTotal).clamp(0.0, 1.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (value != null) Text(value.fileName),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: fraction,
                semanticsLabel: 'Copying',
                semanticsValue: fraction == null
                    ? null
                    : '${(fraction * 100).round()} percent',
              ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          key: relocateCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: onCancel,
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Shown while the picked documents are checked and linked.
class _ReadyDialog extends StatelessWidget {
  const _ReadyDialog({required this.title, required this.onCancel});

  final String title;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: relocateReadyKey,
      scrollable: true,
      title: Semantics(
        header: true,
        liveRegion: true,
        child: Text('Getting ready for "$title"'),
      ),
      content: const LinearProgressIndicator(semanticsLabel: 'Getting ready'),
      actions: [
        TextButton(
          key: relocateReadyCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: onCancel,
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({required this.title, required this.items});

  final String title;
  final List<RelocateItem> items;

  @override
  Widget build(BuildContext context) {
    const minimum = Size(48, 48);
    final names = items.map((i) => '"${i.fileName}"').join(', ');
    return AlertDialog(
      key: relocateConfirmKey,
      scrollable: true,
      title: Semantics(header: true, child: const Text('Use this file?')),
      content: Text(
        '$names does not have the name or the length of the missing '
        'file${items.length == 1 ? '' : 's'} of "$title". Use '
        '${items.length == 1 ? 'it' : 'them'} anyway? Your place in the '
        'book is kept.',
      ),
      actions: [
        TextButton(
          key: relocateConfirmCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: minimum),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: relocateConfirmUseKey,
          style: FilledButton.styleFrom(minimumSize: minimum),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Use this file'),
        ),
      ],
    );
  }
}
