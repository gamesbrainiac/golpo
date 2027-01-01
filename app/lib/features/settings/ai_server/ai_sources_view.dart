/// The list of AI sources in Settings > AI summaries, once there are several
/// (add-book-summaries design D22): one tap chooses the one that all books
/// use, and a button opens the page of each.
library;

import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_screen.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/shell/unsaved_input.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const aiSourcesMessageKey = ValueKey('ai-sources-message');
const aiSourcesNoneKey = ValueKey('ai-sources-none');
const aiSourceAddKey = ValueKey('ai-source-add');

/// Keys of the parts of the source [id]: what chooses it, what opens it, and
/// what removes it again.
ValueKey<String> aiSourceKey(String id) => ValueKey('ai-source-$id');
ValueKey<String> aiSourceOpenKey(String id) => ValueKey('ai-source-open-$id');
ValueKey<String> aiSourceRemoveAgainKey(String id) =>
    ValueKey('ai-source-remove-again-$id');

const _minTarget = Size(48, 48);

/// What [source] is called on the screen.
String aiSourceTitle(AiSource? source) => switch (source?.name) {
  null || '' => aiSourceUnnamed,
  final name => name,
};

/// See the library comment.
class AiSourcesView extends ConsumerStatefulWidget {
  const AiSourcesView({required this.setup, super.key});

  final AiServerSetup setup;

  @override
  ConsumerState<AiSourcesView> createState() => _AiSourcesViewState();
}

class _AiSourcesViewState extends ConsumerState<AiSourcesView> {
  var _saving = false;
  String? _error;

  Future<void> _use(String? id) async {
    if (id == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? error;
    try {
      await ref.read(aiServerProvider.notifier).use(id);
    } on Object catch (e) {
      error = aiServerErrorText(e);
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    final setup = widget.setup;
    final canChoose = setup.sources.any((s) => !s.isRemovalUnfinished);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: GolpoSpacing.md),
        const Text(aiSourcesIntro),
        if (setup.inUse == null && canChoose)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                aiSourcesNoneInUse,
                key: aiSourcesNoneKey,
                style: TextStyle(color: palette.accent),
              ),
            ),
          ),
        const SizedBox(height: GolpoSpacing.md),
        RadioGroup<String>(
          groupValue: setup.inUse?.id,
          onChanged: (id) => unawaited(_use(id)),
          child: Semantics(
            role: SemanticsRole.radioGroup,
            explicitChildNodes: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final source in setup.sources)
                  source.isRemovalUnfinished
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: GolpoSpacing.md,
                          ),
                          child: AiSourceRemovalUnfinished(
                            source: source,
                            showsName: true,
                          ),
                        )
                      : _row(source),
              ],
            ),
          ),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                error,
                key: aiSourcesMessageKey,
                style: TextStyle(color: palette.danger),
              ),
            ),
          ),
        const SizedBox(height: GolpoSpacing.lg),
        const AiSourceAddButton(),
        const SizedBox(height: GolpoSpacing.xl),
      ],
    );
  }

  Widget _row(AiSource source) {
    final name = aiSourceTitle(source);
    return Row(
      children: [
        Expanded(
          child: RadioListTile<String>(
            key: aiSourceKey(source.id),
            value: source.id,
            enabled: !_saving,
            contentPadding: EdgeInsets.zero,
            title: Text(name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(source.modelName ?? aiSourceNoModel),
                if (source.id == widget.setup.inUse?.id)
                  const Text(aiSourceInUse),
              ],
            ),
          ),
        ),
        IconButton(
          key: aiSourceOpenKey(source.id),
          tooltip: aiSourceOpen(name),
          constraints: BoxConstraints.tight(_minTarget),
          icon: const Icon(Icons.tune),
          onPressed: () => unawaited(context.push(aiSourceLocation(source.id))),
        ),
      ],
    );
  }
}

/// Opens the page for a new source. [isAnother]: below the only one there is,
/// with a word on what it is good for.
class AiSourceAddButton extends StatelessWidget {
  const AiSourceAddButton({this.isAnother = false, super.key});

  final bool isAnother;

  /// With a second source the page below becomes the list, without the fields
  /// it has now.
  Future<void> _add(BuildContext context) async {
    if (!await UnsavedInput.mayDrop(context) || !context.mounted) return;
    await context.push(aiSourceAddLocation);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton.icon(
        key: aiSourceAddKey,
        style: TextButton.styleFrom(
          minimumSize: _minTarget,
          padding: EdgeInsets.zero,
        ),
        icon: const Icon(Icons.add),
        label: Text(isAnother ? aiSourceAddAnother : aiSourceAdd),
        onPressed: () => unawaited(_add(context)),
      ),
      if (isAnother)
        Padding(
          padding: const EdgeInsets.only(bottom: GolpoSpacing.lg),
          child: Text(
            aiSourceAddWhy,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
    ],
  );
}

/// A source that was removed, but of which something is left on the device.
class AiSourceRemovalUnfinished extends ConsumerStatefulWidget {
  const AiSourceRemovalUnfinished({
    required this.source,
    this.showsName = false,
    this.onRemoved,
    super.key,
  });

  final AiSource source;
  final bool showsName;
  final VoidCallback? onRemoved;

  @override
  ConsumerState<AiSourceRemovalUnfinished> createState() =>
      _AiSourceRemovalUnfinishedState();
}

class _AiSourceRemovalUnfinishedState
    extends ConsumerState<AiSourceRemovalUnfinished> {
  var _removing = false;

  Future<void> _remove() async {
    setState(() => _removing = true);
    try {
      await ref.read(aiServerProvider.notifier).remove(widget.source.id);
      if (mounted) widget.onRemoved?.call();
    } on Object {
      // The text that is shown stays true.
    }
    if (mounted) setState(() => _removing = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showsName)
          Text(
            aiSourceTitle(widget.source),
            style: theme.textTheme.titleMedium,
          ),
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            aiSourceRemovalUnfinished,
            style: TextStyle(color: palette.danger),
          ),
        ),
        TextButton(
          key: aiSourceRemoveAgainKey(widget.source.id),
          style: TextButton.styleFrom(
            minimumSize: _minTarget,
            padding: EdgeInsets.zero,
            foregroundColor: palette.danger,
          ),
          onPressed: _removing ? null : () => unawaited(_remove()),
          child: const Text(aiSourceRemoveAgain),
        ),
      ],
    );
  }
}
