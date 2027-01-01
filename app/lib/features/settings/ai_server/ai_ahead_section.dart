/// The switch "Prepare while charging" on the page of the AI server
/// (add-book-summaries design D11 and D14).
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const aiAheadSwitchKey = ValueKey('ai-ahead-switch');

/// See the library comment.
class AiAheadSection extends ConsumerWidget {
  const AiAheadSection({required this.address, super.key});

  final AiServerAddress address;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final stored = ref.watch(aiAheadProvider).value;
    final on = stored ?? false;
    Future<void> set() async =>
        (await ref.read(aiServerRecordProvider.future)).setPreparing(on: !on);
    final isAllowed = mayPrepareAhead(address);
    // What is on can always be turned off.
    final toggle = stored == null || !isAllowed && !on
        ? null
        : () => unawaited(set());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: GolpoSpacing.xl),
        Semantics(
          header: true,
          child: Text(aiAheadHeading, style: theme.textTheme.titleMedium),
        ),
        Semantics(
          key: aiAheadSwitchKey,
          container: true,
          toggled: on,
          enabled: toggle != null,
          label: aiAheadTitle,
          excludeSemantics: true,
          onTap: toggle,
          child: InkWell(
            onTap: toggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  const Expanded(child: Text(aiAheadTitle)),
                  const SizedBox(width: GolpoSpacing.md),
                  Switch(
                    value: on,
                    onChanged: toggle == null ? null : (_) => toggle(),
                  ),
                ],
              ),
            ),
          ),
        ),
        Text(aiAheadExplanation(AiCompany.forAddress(address))),
        const SizedBox(height: GolpoSpacing.sm),
        Text(
          aiAheadLimits(defaultTargetPlatform),
          style: theme.textTheme.bodySmall,
        ),
        if (!isAllowed)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Text(
              aiAheadNeedsHttps,
              style: TextStyle(color: palette.accent),
            ),
          ),
      ],
    );
  }
}
