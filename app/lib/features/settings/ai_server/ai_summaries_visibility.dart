import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the app shows the settings of the AI server.
///
/// It stays `false` while the app can make no summary: no screen may ask for a
/// server and a token that nothing uses. SUM-305 sets it to `true` together
/// with the first screen that makes one.
const aiSummariesAvailable = false;

/// Whether AI summaries are shown to the user. Overridden in tests with `true`.
final aiSummariesShownProvider = Provider<bool>((ref) => aiSummariesAvailable);
