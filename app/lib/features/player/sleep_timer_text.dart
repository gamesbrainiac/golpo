import 'package:golpo/features/player/player_scrubber.dart';
import 'package:golpo_core/golpo_core.dart';

// The words of the sleep timer, in one place.

/// Title of the sheet.
const String sleepSheetTitle = 'Sleep timer';

/// Text under the player's control while no timer runs.
const String sleepControlIdleText = 'Sleep';

/// Spoken label of the player's control while no timer runs.
const String sleepControlIdleLabel = 'Sleep timer';

/// Label of the "End of chapter" choice.
const String sleepEndOfChapterLabel = 'End of chapter';

/// Label of the custom duration field.
const String sleepCustomFieldLabel = 'Custom minutes';

/// Hint under the custom duration field.
const String sleepCustomFieldHelper = '1 to 720 minutes';

/// Label of the button that starts the custom duration.
const String sleepCustomStartLabel = 'Start';

/// Shown when the custom field holds no whole number.
const String sleepCustomNotANumber = 'Enter a whole number of minutes.';

/// Label of the cancel action.
const String sleepCancelLabel = 'Cancel timer';

/// Label of the extend action.
const String sleepExtendLabel = 'Extend';

/// Said after the timer was cancelled.
const String sleepCancelledNotice = 'Sleep timer cancelled';

/// Said after the timer was extended.
const String sleepExtendedNotice = 'Sleep timer extended';

/// Shown in the sheet when the timer has fired and can still be resumed.
const String sleepEndedLine = 'The timer ended. Extend to keep listening.';

/// Label of a preset: "30 minutes".
String sleepPresetLabel(int minutes) => '$minutes minutes';

/// The text under the player's control: the time left as a clock, or "Sleep".
String sleepControlText(SleepTimerState state) =>
    state.isRunning ? formatRemaining(state.remaining) : sleepControlIdleText;

/// The time left as a clock for the sheet.
String sleepRemainingText(SleepTimerState state) =>
    formatRemaining(state.remaining);

/// [d] rounded up to whole minutes.
Duration _ceilMinute(Duration d) {
  if (d.isNegative) return Duration.zero;
  const minute = 60 * 1000000;
  return Duration(minutes: (d.inMicroseconds + minute - 1) ~/ minute);
}

/// What a screen reader says for the player's control: "Sleep timer" or
/// "Sleep timer, 10 minutes left". Rounded up to the minute so the label
/// changes once a minute, not every second.
String sleepControlLabel(SleepTimerState state) => state.isRunning
    ? '$sleepControlIdleLabel, ${spokenDuration(_ceilMinute(state.remaining))} '
          'left'
    : sleepControlIdleLabel;

/// The message of a refused start.
String sleepErrorText(SleepTimerException error) => error.message;

/// Whether the extend action applies to [state] at [now].
bool sleepCanExtend(SleepTimerState state, DateTime now) {
  if (state.lastChosen == null) return false;
  if (state.isRunning) return state.remaining <= sleepExtendWindow;
  final until = state.resumeUntil;
  return state.status == SleepTimerStatus.expired &&
      until != null &&
      !now.toUtc().isAfter(until);
}
