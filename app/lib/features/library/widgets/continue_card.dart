import 'dart:typed_data';

import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/text_metrics.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the continue-listening card.
const continueCardKey = ValueKey('continue-card');

/// Key of the card's resume button.
const continueResumeKey = ValueKey('continue-resume');

/// The widest the card grows, so it does not stretch across a tablet.
const continueCardMaxWidth = 673.0;

/// The side of the card's cover on a tablet (a card 600 points wide or more)
/// and on a phone.
const continueCoverSizeTablet = 152.0;
const continueCoverSizePhone = 104.0;

/// The cover where large text leaves the title too little room beside the
/// larger ones.
const continueCoverSizeSmall = 56.0;

/// Size of the resume button: above the 48 dp Android guideline.
const continueResumeSize = 52.0;

/// The continue-listening card: cover (or the title's initials), title,
/// author, progress and time left, and a resume control.
///
/// Announced as one node ("Continue listening: Dune, 42 percent played, 35
/// minutes left"); the resume button is its own node ("Resume Dune").
class ContinueCard extends StatelessWidget {
  const ContinueCard({
    super.key,
    required this.title,
    this.author,
    this.imageBytes,
    required this.fraction,
    this.timeLeft,
    this.availability,
    required this.onResume,
  });

  final String title;
  final String? author;
  final Uint8List? imageBytes;

  /// Share of the book played, 0 to 1.
  final double fraction;

  /// Audio left; null when the length is unknown.
  final Duration? timeLeft;

  /// What is known about the files; null counts as available.
  final BookAvailability? availability;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final author = this.author?.trim();
    final state = availability?.status ?? AvailabilityStatus.available;
    final percent = (fraction.clamp(0.0, 1.0) * 100).round();
    final left = state == AvailabilityStatus.missing ? null : timeLeft;
    final needsDownload = availability?.needsDownload ?? false;
    final progressText = switch (state) {
      AvailabilityStatus.missing ||
      AvailabilityStatus.partial when needsDownload => 'Not downloaded',
      AvailabilityStatus.missing => 'File missing',
      AvailabilityStatus.partial => 'Partly missing',
      AvailabilityStatus.available => '$percent%',
    };
    final spoken = switch (state) {
      AvailabilityStatus.missing when needsDownload =>
        'not downloaded to this device, cannot be played',
      AvailabilityStatus.partial when needsDownload =>
        '$percent percent played, some files not downloaded',
      AvailabilityStatus.missing =>
        availability?.accessRemoved ?? false
            ? 'file missing, access to it was removed, cannot be played'
            : 'file missing, cannot be played',
      AvailabilityStatus.partial =>
        '$percent percent played, some files missing',
      AvailabilityStatus.available => '$percent percent played',
    };
    final spokenLeft = left == null
        ? ''
        : ', ${spokenShortDuration(left)} left';

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: continueCardMaxWidth),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final large = constraints.maxWidth >= 600
                ? continueCoverSizeTablet
                : continueCoverSizePhone;
            // With large text the title needs room: the cover gives way
            // where less than eight letters of the title would be left.
            final room =
                constraints.maxWidth -
                (GolpoSpacing.lg + GolpoSpacing.md) -
                large -
                GolpoSpacing.xl -
                GolpoSpacing.md -
                continueResumeSize;
            final coverSize =
                room <
                    textWidthOf(
                      context,
                      'abcdefgh',
                      theme.textTheme.titleMedium,
                    )
                ? continueCoverSizeSmall
                : large;
            return Semantics(
              container: true,
              label: 'Continue listening: $title, $spoken$spokenLeft',
              child: Material(
                key: continueCardKey,
                color: palette.raised,
                borderRadius: BorderRadius.circular(GolpoRadii.card),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: GolpoSpacing.lg,
                    top: GolpoSpacing.lg,
                    bottom: GolpoSpacing.lg,
                    end: GolpoSpacing.md,
                  ),
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: BookCover(
                          title: title,
                          imageBytes: imageBytes,
                          size: coverSize,
                          radius: 12,
                        ),
                      ),
                      const SizedBox(width: GolpoSpacing.xl),
                      Expanded(
                        child: ExcludeSemantics(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Continue listening',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: palette.textSecondary,
                                ),
                              ),
                              Text(
                                title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                              if (author != null && author.isNotEmpty)
                                Text(
                                  author,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
                                ),
                              const SizedBox(height: GolpoSpacing.xs),
                              Wrap(
                                spacing: GolpoSpacing.md,
                                children: [
                                  Text(
                                    progressText,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                  if (left != null)
                                    Text(
                                      '${shortDuration(left)} left',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: palette.textSecondary,
                                          ),
                                    ),
                                ],
                              ),
                              // No bar for a book that cannot be played: it
                              // would say how far along it is when it is not
                              // there.
                              if (state == AvailabilityStatus.available) ...[
                                const SizedBox(height: GolpoSpacing.md),
                                ProgressBar(
                                  fraction: fraction,
                                  track: palette.outline,
                                  color: palette.accent,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: GolpoSpacing.md),
                      // One label: the icon's; the tooltip is for long-press and
                      // hover only.
                      Tooltip(
                        message: 'Resume $title',
                        excludeFromSemantics: true,
                        child: IconButton.filled(
                          key: continueResumeKey,
                          onPressed: onResume,
                          icon: Icon(
                            Icons.play_arrow,
                            semanticLabel: 'Resume $title',
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: palette.onAccent,
                            minimumSize: const Size.square(continueResumeSize),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// `1 h 5 min`, `35 min`, `under 1 min`: coarse, rounded up to the minute.
String shortDuration(Duration d) {
  final minutes = d.isNegative ? 0 : (d.inSeconds + 59) ~/ 60;
  if (minutes < 1) return 'under 1 min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

/// [shortDuration] as words: `1 hour 5 minutes`.
String spokenShortDuration(Duration d) {
  final minutes = d.isNegative ? 0 : (d.inSeconds + 59) ~/ 60;
  if (minutes < 1) return 'under 1 minute';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
  return [if (h > 0) unit(h, 'hour'), if (m > 0) unit(m, 'minute')].join(' ');
}
