import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the notice and its button, for tests.
const castNoticeKey = ValueKey('cast-notice');
const castNoticeDismissKey = ValueKey('cast-notice-dismiss');

/// What the players say about the speaker ([castNoticeProvider]):
/// "Reconnecting", that the phone left the network, why the session ended. A
/// live region, so a screen reader hears it appear.
class CastNoticeLine extends ConsumerWidget {
  /// Creates the line for [notice].
  const CastNoticeLine({required this.notice, super.key});

  /// What it says.
  final CastNotice notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Padding(
      key: castNoticeKey,
      padding: const EdgeInsetsDirectional.only(
        start: GolpoSpacing.md,
        bottom: GolpoSpacing.xs,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: GolpoSpacing.md,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              notice.text,
              style: theme.textTheme.bodySmall?.copyWith(color: palette.text),
            ),
          ),
          if (notice.canDismiss)
            TextButton(
              key: castNoticeDismissKey,
              style: TextButton.styleFrom(
                minimumSize: const Size.square(GolpoSizes.minTapTarget),
              ),
              onPressed: ref.read(castNoticeProvider.notifier).dismiss,
              child: const Text('OK'),
            ),
        ],
      ),
    );
  }
}
