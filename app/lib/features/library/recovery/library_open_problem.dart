import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// What the Library screens show when the library database cannot be opened
// (add-library task 1.8). The core says why through a
// `LibraryOpenException`; the app never reaches a database that was not
// opened, so every action that would change the library is simply not on
// these screens. The core has no read-only reader, no export from an
// unopened file and no "start fresh" operation, so the only action is
// "Try again".

/// Key of the newer-version screen.
const libraryNewerVersionKey = ValueKey('library-newer-version');

/// Key of the recovery screen (migration failed, or the file is unreadable).
const libraryRecoveryKey = ValueKey('library-recovery');

/// Key of the recovery banner.
const libraryRecoveryBannerKey = ValueKey('library-recovery-banner');

/// Key of the "Try again" button of either screen.
const libraryOpenRetryKey = ValueKey('library-open-retry');

/// Why the library did not open, given the error of a library read, or null
/// when it is no such failure (which shows the plain error state).
///
/// Taken from the error of the screen's own level provider rather than a
/// provider of its own: watching the database before the first frame would
/// start opening it early (`test/startup_test.dart`).
LibraryOpenOutcome? libraryOpenProblemOf(Object? error) =>
    error is LibraryOpenException ? error.outcome : null;

/// Opens the library again from the start.
void retryOpeningLibrary(WidgetRef ref) {
  ref.invalidate(storageRootProvider);
  ref.invalidate(libraryDatabaseProvider);
}

/// Title of the newer-version screen.
const libraryNewerVersionTitle = 'This library needs a newer Golpo';

/// Message of the newer-version screen. Neutral about where updates come
/// from, so it is right in every edition.
const libraryNewerVersionMessage =
    'This library was saved by a newer version of Golpo, so this version '
    'cannot open it. Update Golpo, then open it again.';

/// The promise made on both screens.
const libraryNewerVersionPromise =
    'Nothing has been changed or deleted. Your books and progress are '
    'exactly as they were.';

/// Title of the recovery banner.
const libraryRecoveryTitle = 'Your library could not be opened normally';

/// The line that says what is switched off.
const libraryRecoveryDisabled =
    'Importing, moving, deleting and changing books is switched off until '
    'the library opens.';

/// What happened, in plain words, for a library that is not newer.
String libraryRecoveryReason(LibraryOpenOutcome outcome) {
  switch (outcome) {
    case LibraryCorrupt():
      return 'The library file could not be read. Golpo has not changed or '
          'deleted it.';
    case LibraryMigrationFailed(:final reason, :final databaseIntact):
      if (!databaseIntact) {
        return 'An update to the library did not finish, and Golpo could not '
            'confirm that the library was put back. The files were left '
            'exactly as found. Nothing was deleted.';
      }
      return switch (reason) {
        LibraryMigrationFailure.insufficientStorage =>
          'There was not enough free space to update the library safely. '
              'Nothing was changed. Free some space, then try again.',
        LibraryMigrationFailure.databaseInUse =>
          'The library was still in use, so it was not updated. Nothing was '
              'changed.',
        LibraryMigrationFailure.createFailed =>
          'A new library could not be created. Nothing was changed. Check the '
              'free space, then try again.',
        _ =>
          'An update to the library did not finish. Your library was put '
              'back exactly as it was.',
      };
    case LibraryNewerSchema():
    case LibraryOpened():
      return libraryNewerVersionMessage;
  }
}

/// The body of a Library screen whose database did not open: the
/// newer-version message or the recovery screen.
class LibraryOpenProblemView extends ConsumerWidget {
  const LibraryOpenProblemView({super.key, required this.outcome});

  final LibraryOpenOutcome outcome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>();
    final muted = palette?.muted ?? theme.colorScheme.onSurfaceVariant;
    final newer = outcome is LibraryNewerSchema;
    final title = newer ? libraryNewerVersionTitle : libraryRecoveryTitle;
    final body = newer
        ? <String>[libraryNewerVersionPromise]
        : <String>[libraryRecoveryReason(outcome), libraryRecoveryDisabled];

    Widget text(String value) => Padding(
      padding: const EdgeInsets.only(top: GolpoSpacing.md),
      child: Text(
        value,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
      ),
    );

    final heading = Semantics(
      header: true,
      child: Text(
        title,
        textAlign: TextAlign.center,
        style: theme.textTheme.titleLarge,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) => CoveredScrollView.box(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(
              0,
              constraints.maxHeight - MediaQuery.paddingOf(context).bottom,
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                key: newer ? libraryNewerVersionKey : libraryRecoveryKey,
                padding: const EdgeInsets.symmetric(
                  vertical: GolpoSpacing.huge,
                  horizontal: GolpoSpacing.screenPadding,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        newer ? Icons.system_update : Icons.lock_outline,
                        size: 48,
                        color: muted,
                      ),
                    ),
                    const SizedBox(height: GolpoSpacing.xxxl),
                    if (newer) ...[
                      heading,
                      text(libraryNewerVersionMessage),
                    ] else
                      // The banner stays on screen; announced once, when it
                      // first appears.
                      Semantics(
                        key: libraryRecoveryBannerKey,
                        container: true,
                        liveRegion: true,
                        child: heading,
                      ),
                    for (final line in body) text(line),
                    const SizedBox(height: GolpoSpacing.xxl),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: FilledButton(
                        key: libraryOpenRetryKey,
                        onPressed: () => retryOpeningLibrary(ref),
                        child: const Text('Try again'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
