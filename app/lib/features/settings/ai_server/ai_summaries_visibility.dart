import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the app can make summaries, and so shows the settings of the AI
/// server and, once one is set up, the Recap tab of the player.
const aiSummariesAvailable = true;

/// Whether AI summaries are shown to the user. Overridden in tests with `true`.
final aiSummariesShownProvider = Provider<bool>((ref) => aiSummariesAvailable);
