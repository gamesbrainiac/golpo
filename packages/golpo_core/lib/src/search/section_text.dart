/// What a section says about its source's state.
library;

import 'search_strings.dart';
import 'source_state.dart';

/// The section message the spec fixes for [state], or null when the wording
/// belongs to a later task (errors, rate limits, sign-in, offline, counts).
String? sectionMessage(SourceState state) => switch (state.status) {
  SourceStatus.timedOut => SearchStrings.takingTooLong,
  _ => null,
};

/// The action a section offers for [state]: "Try again" after a failure or a
/// timeout, otherwise none.
String? sectionAction(SourceState state) => switch (state.status) {
  SourceStatus.failed || SourceStatus.timedOut => SearchStrings.tryAgain,
  _ => null,
};
