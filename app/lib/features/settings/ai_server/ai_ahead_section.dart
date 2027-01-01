/// The switch "Prepare while charging" on the page of an AI source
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
  const AiAheadSection({
    required this.source,
    required this.address,
    required this.isInUse,
    super.key,
  });

  /// The one the switch belongs to.
  final AiSource source;
  final AiServerAddress address;

  /// Only the source in use does anything.
  final bool isInUse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final on = source.isPreparing;
    Future<void> set() =>
        ref.read(aiServerProvider.notifier).setPreparing(source.id, on: !on);
    final isAllowed = mayPrepareAhead(address);
    // What is on can always be turned off.
    final toggle = !isAllowed && !on ? null : () => unawaited(set());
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
        if (!isInUse)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.sm),
            child: Text(aiAheadOnlyInUse, style: theme.textTheme.bodySmall),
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
