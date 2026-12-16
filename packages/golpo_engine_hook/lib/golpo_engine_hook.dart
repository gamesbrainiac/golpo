/// Android-only: lets the app register its platform channels on every Flutter
/// engine (see `EngineHookPlugin` in this package's Android sources).
///
/// **Why.** An app's own channels are usually registered in
/// `MainActivity.configureFlutterEngine`, which runs only when an activity
/// attaches. audio_service starts its Flutter engine without an activity
/// when the media service wakes a killed app (a play press on the media
/// notification or on the system's resume card, a headset button, or the
/// system UI asking for media to resume after a reboot). That engine runs
/// `main` and restores the last book, which for a linked book needs the
/// documents channel: without it the restore failed and the press was lost.
/// Flutter registers every plugin on every engine it creates, so this plugin
/// hands each engine to the app's `Application`, which registers its
/// channels there (PLY-604).
///
/// There is no Dart API.
library;
