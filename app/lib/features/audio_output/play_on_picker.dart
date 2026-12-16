import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the placeholder's row for the current output, for tests.
const playOnCurrentKey = ValueKey('play-on-current');

/// What the Output control says it does, for its tooltip and screen-reader
/// hint (every Output control uses these two).
const outputControlHint = 'Opens the output list';

/// The single seam of the Output controls (full player, landscape player,
/// mini player): they all call this to open the "Play on" picker.
///
/// TODO(PLY-704): replace the body with the real picker (volume control,
/// live rows from the output coordinator, This phone, Cast, system-picker
/// button). Until then it opens [PlayOnPlaceholderSheet], so the control is
/// never dead.
Future<void> showPlayOnPicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const PlayOnPlaceholderSheet(),
  );
}

/// PLACEHOLDER for PLY-704: "Play on" with the current output only.
class PlayOnPlaceholderSheet extends ConsumerWidget {
  const PlayOnPlaceholderSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final route = outputRouteOrDefault(ref.watch(outputRouteProvider));
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: GolpoSpacing.screenPadding,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Play on', style: theme.textTheme.titleLarge),
          ),
          const SizedBox(height: GolpoSpacing.md),
          Semantics(
            key: playOnCurrentKey,
            container: true,
            label: '${outputLabel(route)}, current',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: GolpoSizes.minTapTarget,
              ),
              child: Row(
                children: [
                  Icon(outputIcon(route), color: palette.accent),
                  const SizedBox(width: GolpoSpacing.md),
                  Expanded(child: Text(outputLabel(route))),
                ],
              ),
            ),
          ),
          const SizedBox(height: GolpoSpacing.lg),
        ],
      ),
    );
  }
}
