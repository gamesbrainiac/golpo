import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/import/import_modal.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the duplicate dialog's content.
const duplicateDialogKey = ValueKey('duplicate-dialog');

/// Key of the Skip button.
const duplicateSkipKey = ValueKey('duplicate-skip');

/// Key of the Keep both button.
const duplicateKeepBothKey = ValueKey('duplicate-keep-both');

/// Key of the Replace button.
const duplicateReplaceKey = ValueKey('duplicate-replace');

/// Key of the Cancel import button.
const duplicateCancelKey = ValueKey('duplicate-cancel');

/// Key of the "apply to all" switch.
const duplicateApplyAllKey = ValueKey('duplicate-apply-all');

/// Title of the duplicate dialog.
const duplicateDialogTitle = 'Already in your library';

/// Which duplicate question has been claimed for display, so only one of the
/// Library screens that listen opens its dialog.
class _ClaimedQuestion extends Notifier<int> {
  @override
  int build() => 0;

  bool claim(int id) {
    if (id <= state) return false;
    state = id;
    return true;
  }
}

final _claimedQuestionProvider = NotifierProvider<_ClaimedQuestion, int>(
  _ClaimedQuestion.new,
);

/// Opens the duplicate dialog for the flow's open question, once per
/// question, from whichever listening screen sees it first.
///
/// Rules: the import is paused on the question; the dialog is modal and can
/// only be closed by a choice (system back chooses Skip for this one
/// duplicate); it opens above the progress sheet when that is showing and
/// the sheet is simply there again once the dialog closes.
void showDuplicateDialogIfNeeded(BuildContext context, WidgetRef ref) {
  final question = ref.read(importFlowProvider).duplicate;
  if (question == null) return;
  if (!ref.read(_claimedQuestionProvider.notifier).claim(question.id)) return;
  SchedulerBinding.instance
    ..addPostFrameCallback((_) {
      if (!context.mounted) return;
      // The user may have cancelled in the meantime.
      if (ref.read(importFlowProvider).duplicate?.id != question.id) return;
      showImportModal<void>(
        context,
        dismissible: false,
        builder: (_) => DuplicateChoicePanel(question: question),
      );
    })
    ..ensureVisualUpdate();
}

/// The content of the duplicate dialog.
class DuplicateChoicePanel extends ConsumerStatefulWidget {
  const DuplicateChoicePanel({super.key, required this.question});

  final DuplicateQuestion question;

  @override
  ConsumerState<DuplicateChoicePanel> createState() =>
      _DuplicateChoicePanelState();
}

class _DuplicateChoicePanelState extends ConsumerState<DuplicateChoicePanel> {
  final _titleFocus = FocusNode(debugLabel: 'duplicate dialog title');
  bool _all = false;
  bool _answered = false;

  @override
  void dispose() {
    _titleFocus.dispose();
    super.dispose();
  }

  void _answer(DuplicateChoice choice, {bool all = false}) {
    if (_answered) return;
    _answered = true;
    ref
        .read(importFlowProvider.notifier)
        .answerDuplicate(
          widget.question.id,
          DuplicateDecision(choice, applyToAll: all),
        );
  }

  /// Closes the dialog when the question is gone: answered here, or ended by
  /// a cancel from elsewhere.
  void _closeWhenGone(int? openId) {
    if (openId == widget.question.id) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      importFlowProvider.select((s) => s.duplicate?.id),
      (_, id) => _closeWhenGone(id),
    );
    final info = widget.question.info;
    final existing = info.existing.title;
    final incoming = info.incomingTitle;
    final files = info.incomingFileNames.length;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const minimum = Size(importModalTarget, importModalTarget);
    final more = _all ? ', for all remaining duplicates' : '';
    return PopScope(
      // System back is "Skip" for this one duplicate: the least destructive
      // answer, and the import goes on.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _answer(DuplicateChoice.skip);
      },
      child: Padding(
        key: duplicateDialogKey,
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Focus(
                focusNode: _titleFocus,
                autofocus: true,
                child: Semantics(
                  header: true,
                  child: Text(
                    duplicateDialogTitle,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('You are importing', style: theme.textTheme.bodyMedium),
              Text(
                files > 1 ? '$incoming ($files files)' : incoming,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text('It matches the book', style: theme.textTheme.bodyMedium),
              Text(existing, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SwitchListTile(
                key: duplicateApplyAllKey,
                contentPadding: EdgeInsets.zero,
                title: const Text('Apply to all remaining duplicates'),
                value: _all,
                onChanged: (v) => setState(() => _all = v),
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: duplicateSkipKey,
                style: FilledButton.styleFrom(minimumSize: minimum),
                onPressed: () => _answer(DuplicateChoice.skip, all: _all),
                child: Text(
                  'Skip',
                  semanticsLabel: 'Skip, keep existing book $existing$more',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: duplicateKeepBothKey,
                style: OutlinedButton.styleFrom(minimumSize: minimum),
                onPressed: () => _answer(DuplicateChoice.keepBoth, all: _all),
                child: Text(
                  'Keep both',
                  semanticsLabel:
                      'Keep both, import as a second book next to '
                      '$existing$more',
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: duplicateReplaceKey,
                style: FilledButton.styleFrom(
                  minimumSize: minimum,
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => _answer(DuplicateChoice.replace, all: _all),
                child: Text(
                  'Replace',
                  semanticsLabel: 'Replace existing book $existing$more',
                ),
              ),
              _Note(
                'Replace deletes the old audio files and puts the new ones in '
                "their place. Your progress and the book's place in the "
                'library are kept.',
                theme,
              ),
              const SizedBox(height: 8),
              TextButton(
                key: duplicateCancelKey,
                style: TextButton.styleFrom(minimumSize: minimum),
                onPressed: () => _answer(DuplicateChoice.cancel),
                child: const Text('Cancel import'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, this.theme);

  final String text;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(text, style: theme.textTheme.bodySmall),
  );
}
