/// The sheets of Settings > AI summaries: the model and the context size.
library;

import 'package:flutter/semantics.dart';
import 'package:golpo/features/settings/ai_server/ai_server_store.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const aiModelSheetKey = ValueKey('ai-model-sheet');
const aiModelFieldKey = ValueKey('ai-model-field');
const aiModelSaveKey = ValueKey('ai-model-save');
const aiContextSheetKey = ValueKey('ai-context-sheet');

/// Key of the entry of the model [name].
ValueKey<String> aiModelOptionKey(String name) =>
    ValueKey('ai-model-option-$name');

/// Key of the entry of the size [tokens].
ValueKey<String> aiContextOptionKey(int tokens) =>
    ValueKey('ai-context-option-$tokens');

/// Lets the user choose one of [models], the list of the server, or type a
/// name, for a server that has no list. Null when the sheet was closed.
Future<String?> pickAiModel(
  BuildContext context, {
  required List<String> models,
  required String? current,
}) => _sheet(context, (_) => _ModelSheet(models: models, current: current));

/// Lets the user choose a context size. Null when the sheet was closed.
Future<int?> pickAiContextSize(BuildContext context, {required int current}) =>
    _sheet(context, (_) => _ContextSheet(current: current));

Future<T?> _sheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Above the shell, which the on-screen keyboard has already shrunk.
      useRootNavigator: true,
      showDragHandle: true,
      builder: builder,
    );

class _ModelSheet extends StatefulWidget {
  const _ModelSheet({required this.models, required this.current});

  final List<String> models;
  final String? current;

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  late final _name = TextEditingController(
    text: widget.models.contains(widget.current) ? '' : widget.current,
  );
  String? _error;

  /// Control characters and invisible ones, which a paste can bring along.
  static final _odd = RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', unicode: true);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 200 || _odd.hasMatch(name)) {
      setState(() => _error = aiServerModelInvalid);
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final models = widget.models;
    // Lazy: a server can offer hundreds of models.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: RadioGroup<String>(
        groupValue: widget.current,
        onChanged: (name) => Navigator.of(context).pop(name),
        child: CustomScrollView(
          key: aiModelSheetKey,
          shrinkWrap: true,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: GolpoSpacing.xl),
              sliver: SliverToBoxAdapter(
                child: Semantics(
                  header: true,
                  child: Text(
                    aiServerModelChoose,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
            ),
            SliverList.builder(
              itemCount: models.length,
              itemBuilder: (_, i) => RadioListTile<String>(
                key: aiModelOptionKey(models[i]),
                value: models[i],
                title: Text(models[i]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.all(GolpoSpacing.xl),
              sliver: SliverToBoxAdapter(child: _typed(models.isEmpty)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typed(bool only) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(only ? aiServerModelTypeOnly : aiServerModelType),
      const SizedBox(height: GolpoSpacing.md),
      TextField(
        key: aiModelFieldKey,
        controller: _name,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: aiServerModelFieldLabel,
          errorText: _error,
          errorMaxLines: 3,
        ),
        onSubmitted: (_) => _save(),
      ),
      const SizedBox(height: GolpoSpacing.md),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton(
          key: aiModelSaveKey,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _save,
          child: const Text(aiServerModelUse),
        ),
      ),
    ],
  );
}

class _ContextSheet extends StatelessWidget {
  const _ContextSheet({required this.current});

  final int current;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: aiContextSheetKey,
    padding: const EdgeInsets.only(bottom: GolpoSpacing.xl),
    child: RadioGroup<int>(
      groupValue: current,
      onChanged: (tokens) => Navigator.of(context).pop(tokens),
      child: Semantics(
        role: SemanticsRole.radioGroup,
        explicitChildNodes: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: GolpoSpacing.xl),
              child: Semantics(
                header: true,
                child: Text(
                  aiServerContextLabel,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(
                horizontal: GolpoSpacing.xl,
                vertical: GolpoSpacing.md,
              ),
              child: Text(aiServerContextExplanation),
            ),
            for (final tokens in aiServerContextSizes)
              RadioListTile<int>(
                key: aiContextOptionKey(tokens),
                value: tokens,
                title: Text(aiServerContextSize(tokens)),
                subtitle: Text(aiServerContextWords(tokens)),
              ),
          ],
        ),
      ),
    ),
  );
}
