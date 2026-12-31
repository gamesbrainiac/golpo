/// TEST SUPPORT ONLY. Fakes for the playback interfaces, shared with other
/// packages' tests (`import 'package:golpo_core/playback/testing.dart';`).
/// Not exported from `golpo_core.dart`; production code must not import it.
library;

export 'testing/fake_audio_backend.dart';
export 'testing/fake_audio_session_port.dart';
export 'testing/fake_book_source.dart';
export 'testing/fake_bookmark_store.dart';
export 'testing/fake_cast_client.dart';
export 'testing/fake_clock.dart';
export 'testing/fake_decrypting_source.dart';
export 'testing/fake_local_network_monitor.dart';
export 'testing/fake_local_notifier.dart';
export 'testing/fake_local_output_port.dart';
export 'testing/fake_media_session_port.dart';
export 'testing/fake_nearby_devices_permission_port.dart';
export 'testing/fake_notification_permission_port.dart';
export 'testing/fake_output_route_source.dart';
export 'testing/fake_playback_store.dart';
export 'testing/fake_remote_media_addresses.dart';
export 'testing/fake_system_voice.dart';
export 'testing/simulated_cast_receiver.dart';
