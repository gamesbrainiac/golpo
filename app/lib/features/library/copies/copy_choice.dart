/// The choice between copies of one audiobook (add-search-and-downloads task
/// 4.10). Opened only by the listener, from the book's row or page.
library;

import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_providers.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/library/copies/copies_providers.dart';
import 'package:golpo/features/library/copies/copies_text.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/widgets/scrolling_dialog.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const copyChoiceKey = ValueKey('copy-choice');
const copyChoiceCancelKey = ValueKey('copy-choice-cancel');
const copyChoiceConfirmKey = ValueKey('copy-choice-confirm');
const copyChoiceKeepAllKey = ValueKey('copy-choice-keep-all');
const copyChoiceEffectKey = ValueKey('copy-choice-effect');
const copyChoiceResultKey = ValueKey('copy-choice-result');

/// The option of copy [index].
ValueKey<String> copyChoiceOptionKey(int index) =>
    ValueKey('copy-choice-$index');

/// Asks which of [copies] of [book] stays, and does it when confirmed.
/// Cancel, and closing the dialog, change nothing.
Future<void> chooseCopy(
  BuildContext context,
  WidgetRef ref,
  LibraryBook book,
  BookCopies copies,
) async {
  // Read now: the row may be gone when the work is done.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final closeColor = Theme.of(context).colorScheme.onInverseSurface;
  final choice = await showDialog<_Choice>(
    context: context,
    builder: (_) => _CopyDialog(title: book.title, copies: copies),
  );
  if (choice == null) return;
  String message;
  try {
    final keeper = await container.read(bookCopyKeeperProvider.future);
    final kept = choice.kept;
    if (kept == null) {
      await keeper.keepAll(book.id, copies);
      return;
    }
    final result = await keeper.keepOnly(book.id, copies, kept: kept);
    message = switch (result) {
      KeepCopyDone() => CopiesText.done(kept, result),
      KeepCopyRefused(:final reason) => CopiesText.refused(reason),
    };
    // The card and the row show what is true now.
    container.invalidate(chapterMatchSummaryProvider(book.id));
    final availability = await container.read(
      libraryAvailabilityProvider.future,
    );
    await availability.checkBook(book.id);
  } on Object {
    message = CopiesText.refused(KeepCopyRefusal.failed);
  }
  if (messenger == null || !messenger.mounted) return;
  messenger.showSnackBar(
    SnackBar(
      key: copyChoiceResultKey,
      content: Text(message, semanticsLabel: DownloadsText.spoken(message)),
      duration: const Duration(seconds: 10),
      showCloseIcon: true,
      closeIconColor: closeColor,
    ),
  );
}

/// The confirmed choice: a copy, or every copy when [kept] is null.
final class _Choice {
  const _Choice(this.kept);

  final int? kept;
}

class _CopyDialog extends StatefulWidget {
  const _CopyDialog({required this.title, required this.copies});

  final String title;
  final BookCopies copies;

  @override
  State<_CopyDialog> createState() => _CopyDialogState();
}

class _CopyDialogState extends State<_CopyDialog> {
  /// The value of "Keep both".
  static const _all = -1;

  late int _value = widget.copies.suggested;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final copies = widget.copies;
    final count = copies.copies.length;
    final kept = _value == _all ? null : _value;
    final deletes = kept != null && copies.freedBytes(kept) > 0;
    final effect = CopiesText.effect(copies, kept);
    const minimum = Size(48, 48);
    return ScrollingDialog(
      key: copyChoiceKey,
      title: Semantics(header: true, child: const Text(CopiesText.title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(CopiesText.intro(widget.title, count)),
          const SizedBox(height: 8),
          RadioGroup<int>(
            groupValue: _value,
            onChanged: (v) => setState(() => _value = v ?? _value),
            child: Semantics(
              role: SemanticsRole.radioGroup,
              explicitChildNodes: true,
              child: Column(
                children: [
                  for (final c in copies.copies)
                    RadioListTile<int>(
                      key: copyChoiceOptionKey(c.index),
                      value: c.index,
                      contentPadding: EdgeInsets.zero,
                      title: Text(CopiesText.name(c.index)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            CopiesText.facts(c),
                            semanticsLabel: DownloadsText.spoken(
                              CopiesText.factsSpoken(c),
                            ),
                          ),
                          if (c.index == copies.suggested)
                            Text(
                              CopiesText.suggestion(copies.suggestionReason),
                            ),
                        ],
                      ),
                    ),
                  RadioListTile<int>(
                    key: copyChoiceKeepAllKey,
                    value: _all,
                    contentPadding: EdgeInsets.zero,
                    title: Text(CopiesText.keepAll(count)),
                    subtitle: const Text(CopiesText.keepAllFacts),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              effect,
              key: copyChoiceEffectKey,
              semanticsLabel: DownloadsText.spoken(effect),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: copyChoiceCancelKey,
          autofocus: true,
          style: TextButton.styleFrom(minimumSize: minimum),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(CopiesText.cancel),
        ),
        FilledButton(
          key: copyChoiceConfirmKey,
          style: FilledButton.styleFrom(
            minimumSize: minimum,
            backgroundColor: deletes ? palette.danger : null,
            foregroundColor: deletes ? theme.colorScheme.onError : null,
          ),
          onPressed: () => Navigator.of(context).pop(_Choice(kept)),
          child: Text(
            kept == null ? CopiesText.keepAll(count) : CopiesText.keepOne,
          ),
        ),
      ],
    );
  }
}
