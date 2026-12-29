// Settings > Unlinked texts (add-companion-texts task 1.22; spec
// companion-texts "Unlinked texts on this device"). Every text on the device
// that no audiobook is linked to, with its format and size, the total, and per
// row Link to a book and Delete. Link opens a picker of library audiobooks that
// have no text; Delete asks first and says it cannot be undone.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart' show formatDownloadBytes;
import 'package:material_ui/material_ui.dart';

/// Route name and path (under Settings) of the screen.
const unlinkedTextsRouteName = 'unlinkedTexts';
const unlinkedTextsRoutePath = 'unlinked-texts';
const unlinkedTextsLocation = '${AppRoutes.settings}/$unlinkedTextsRoutePath';

/// Keys for tests.
const unlinkedTextsRowKey = ValueKey('unlinked-texts-settings-row');
const unlinkedTextsBackKey = ValueKey('unlinked-texts-back');
const unlinkedTextsEmptyKey = ValueKey('unlinked-texts-empty');
const unlinkedTextsTotalKey = ValueKey('unlinked-texts-total');
const unlinkedTextsDeleteConfirmKey = ValueKey('unlinked-texts-delete-confirm');
const unlinkedTextsDeleteCancelKey = ValueKey('unlinked-texts-delete-cancel');
const unlinkedTextsPickerKey = ValueKey('unlinked-texts-picker');

/// The Settings row (a row of its own, not in a section), placed right after the Downloads section.
const unlinkedTextsRowLabel = 'Unlinked texts';

/// Shown when the list is empty.
const unlinkedTextsEmptyText =
    'No unlinked texts. A text appears here after you unlink it from its '
    'audiobook with "Keep file".';

/// Minimum target size (44 pt).
const _minTarget = 44.0;

/// The Settings row that opens the list.
class UnlinkedTextsSettingsRow extends StatelessWidget {
  const UnlinkedTextsSettingsRow({super.key});

  @override
  Widget build(BuildContext context) {
    void open() => unawaited(context.push(unlinkedTextsLocation));
    return Semantics(
      button: true,
      label: unlinkedTextsRowLabel,
      container: true,
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        key: unlinkedTextsRowKey,
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: const Row(
            children: [
              Expanded(child: Text(unlinkedTextsRowLabel)),
              Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings > Unlinked texts.
class UnlinkedTextsScreen extends StatelessWidget {
  const UnlinkedTextsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: unlinkedTextsRowLabel,
      leading: IconButton(
        key: unlinkedTextsBackKey,
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(AppRoutes.settings),
      ),
      children: const [Expanded(child: _UnlinkedBody())],
    );
  }
}

class _UnlinkedBody extends ConsumerStatefulWidget {
  const _UnlinkedBody();

  @override
  ConsumerState<_UnlinkedBody> createState() => _UnlinkedBodyState();
}

class _UnlinkedBodyState extends ConsumerState<_UnlinkedBody> {
  /// Text ids with an action in flight: a second tap does nothing.
  final _busy = <String>{};

  /// Where focus goes when a row disappears: the total or the empty state.
  final _anchor = FocusNode(debugLabel: 'unlinked-texts-anchor');

  @override
  void dispose() {
    _anchor.dispose();
    super.dispose();
  }

  /// Runs [action] for text [id] once; returns without running it when an
  /// action on that text is already in flight.
  Future<void> _once(String id, Future<void> Function() action) async {
    if (!_busy.add(id)) return;
    try {
      await action();
    } finally {
      _busy.remove(id);
    }
  }

  void _focusAnchorAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _anchor.requestFocus();
    });
  }

  Future<void> _delete(UnlinkedText text) => _once(text.id, () async {
    final say = announcerFor(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Semantics(header: true, child: Text('Delete "${text.title}"?')),
        content: const Text(
          'This removes the file and everything kept for it: its matches, '
          'reading position and corrections. This cannot be undone.',
        ),
        actions: [
          TextButton(
            key: unlinkedTextsDeleteCancelKey,
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: unlinkedTextsDeleteConfirmKey,
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Delete "${text.title}"'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final outcome = await ref.read(unlinkedTextsPortProvider).delete(text.id);
    if (!mounted) return;
    say(switch (outcome) {
      UnlinkedOutcome.done => 'Deleted "${text.title}".',
      UnlinkedOutcome.notFound =>
        '"${text.title}" is no longer on this device.',
      UnlinkedOutcome.failed =>
        'Could not delete "${text.title}". It is still on this device.',
    });
    _focusAnchorAfterFrame();
  });

  Future<void> _link(UnlinkedText text) => _once(text.id, () async {
    final say = announcerFor(context);
    final port = ref.read(unlinkedTextsPortProvider);
    final books = await port.booksWithoutText();
    if (!mounted) return;
    final chosen = await showDialog<LinkableBook>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: unlinkedTextsPickerKey,
        scrollable: true,
        title: Semantics(
          header: true,
          child: Text('Link "${text.title}" to a book'),
        ),
        content: books.isEmpty
            ? const Text('Every audiobook in your library already has a text.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final book in books)
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: _minTarget),
                      child: InkWell(
                        onTap: () => Navigator.of(dialogContext).pop(book),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    final outcome = await port.link(text.id, chosen.bookId);
    if (!mounted) return;
    say(switch (outcome) {
      UnlinkedOutcome.done => 'Linked "${text.title}" to "${chosen.title}".',
      UnlinkedOutcome.notFound =>
        '"${text.title}" is no longer on this device.',
      UnlinkedOutcome.failed =>
        'Could not link "${text.title}". Nothing changed.',
    });
    if (outcome != UnlinkedOutcome.failed) _focusAnchorAfterFrame();
  });

  @override
  Widget build(BuildContext context) {
    final texts = ref.watch(unlinkedTextsProvider);
    final theme = Theme.of(context);
    // A Material ancestor for the ink of the rows and the dialogs' host.
    return Material(
      type: MaterialType.transparency,
      child: texts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            const Center(child: Text('Unlinked texts could not be read.')),
        data: (list) {
          if (list.isEmpty) {
            return CoveredListView(
              children: [
                Focus(
                  focusNode: _anchor,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      unlinkedTextsEmptyText,
                      key: unlinkedTextsEmptyKey,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ),
              ],
            );
          }
          final total = list.fold<int>(0, (sum, t) => sum + t.sizeBytes);
          return CoveredListView(
            children: [
              Focus(
                focusNode: _anchor,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  child: Text(
                    'Total: ${formatDownloadBytes(total)}',
                    key: unlinkedTextsTotalKey,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              for (final text in list)
                _UnlinkedRow(
                  text: text,
                  busy: _busy.contains(text.id),
                  onLink: () => unawaited(_link(text)),
                  onDelete: () => unawaited(_delete(text)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _UnlinkedRow extends StatelessWidget {
  const _UnlinkedRow({
    required this.text,
    required this.busy,
    required this.onLink,
    required this.onDelete,
  });

  final UnlinkedText text;
  final bool busy;
  final VoidCallback onLink;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = formatDownloadBytes(text.sizeBytes);
    final sentence = '${text.title}, ${text.format}, $size';
    final enabled = !busy;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // One node for a screen reader: the sentence, nothing else.
          Semantics(
            container: true,
            label: sentence,
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  Text(
                    '${text.format} · $size',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          // Wrap, so the two actions move to a second line at large text.
          Wrap(
            children: [
              _RowAction(
                key: ValueKey('unlinked-link-${text.id}'),
                label: 'Link "${text.title}" to a book',
                text: 'Link to a book',
                onTap: enabled ? onLink : null,
              ),
              _RowAction(
                key: ValueKey('unlinked-delete-${text.id}'),
                label: 'Delete "${text.title}"',
                text: 'Delete',
                onTap: enabled ? onDelete : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One labelled action of a row: a 44 pt target, announced as its label.
class _RowAction extends StatelessWidget {
  const _RowAction({
    super.key,
    required this.label,
    required this.text,
    required this.onTap,
  });

  final String label;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      container: true,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: _minTarget,
            minHeight: _minTarget,
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(text, maxLines: 1),
            ),
          ),
        ),
      ),
    );
  }
}
