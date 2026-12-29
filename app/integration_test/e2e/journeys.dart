// The device journeys by name, in the order `make e2e-android` and `make
// e2e-ios` run them. The scripts share the same list (tools/e2e-android/journeys.mjs), which
// also says what cannot run on which platform; its test compares the two.
library;

import '../background_engine_test.dart' as background_engine;
import '../companion_text_faults_test.dart' as companion_text_faults;
import '../companion_text_journey_test.dart' as companion_text;
import '../download_faults_test.dart' as download_faults;
import '../estimate_test.dart' as estimate;
import '../grouping_journey_test.dart' as grouping;
import '../incoming_files_test.dart' as incoming_files;
import '../ios_keyboard_test.dart' as ios_keyboard;
import '../ios_link_test.dart' as ios_link;
import '../ios_linked_playback_test.dart' as ios_linked_playback;
import '../listening_journey_test.dart' as listening;
import '../mock_store_faults_test.dart' as mock_store_faults;
import '../mock_store_journey_test.dart' as mock_store;
import '../playback_journey_test.dart' as playback;
import '../plugin_isolation_playback_test.dart' as plugin_isolation;
import '../plugin_journey_test.dart' as plugin_journey;
import '../plugin_sandbox_test.dart' as plugin_sandbox;
import '../search_download_play_test.dart' as search_download_play;
import '../sign_in_web_view_test.dart' as sign_in_web_view;
import '../text_reader_perf_test.dart' as text_reader_perf;
import '../text_scroll_test.dart' as text_scroll;

/// One journey: the `main` that declares its tests, and how time runs.
final class Journey {
  const Journey(this.declare, {this.simulatedTime = false});

  final void Function() declare;

  /// True for the journeys that simulate hours of listening or time single
  /// frames by hand: they keep the host's test binding (simulated time, the
  /// test draws no frame on the display). The others run in real time on the
  /// real display.
  final bool simulatedTime;
}

const journeys = <String, Journey>{
  'playback': Journey(playback.main),
  'estimate': Journey(estimate.main, simulatedTime: true),
  'text-reader-perf': Journey(text_reader_perf.main, simulatedTime: true),
  'text-scroll': Journey(text_scroll.main),
  'grouping': Journey(grouping.main),
  'incoming-files': Journey(incoming_files.main),
  'ios-link': Journey(ios_link.main),
  'ios-linked-playback': Journey(ios_linked_playback.main),
  'ios-keyboard': Journey(ios_keyboard.main),
  'sign-in-web-view': Journey(sign_in_web_view.main),
  'plugin-sandbox': Journey(plugin_sandbox.main),
  'plugin-journey': Journey(plugin_journey.main),
  'search-download-play': Journey(search_download_play.main),
  'download-faults': Journey(download_faults.main),
  'background-engine': Journey(background_engine.main),
  'companion-text': Journey(companion_text.main),
  'companion-text-faults': Journey(companion_text_faults.main),
  'listening': Journey(listening.main),
  'mock-store': Journey(mock_store.main),
  'mock-store-expired-token': Journey(mock_store_faults.expiredToken),
  'mock-store-rate-limit': Journey(mock_store_faults.rateLimit),
  'mock-store-slow': Journey(mock_store_faults.slowStore),
  'mock-store-corrupt-file': Journey(mock_store_faults.corruptFile),
  'mock-store-no-credits': Journey(mock_store_faults.noCredits),
  'mock-store-refused': Journey(mock_store_faults.refusedCredit),
  'plugin-isolation': Journey(plugin_isolation.main),
};
