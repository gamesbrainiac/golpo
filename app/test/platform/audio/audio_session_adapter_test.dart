import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/audio_session_adapter.dart';
import 'package:golpo/platform/audio/spoken_audio_session.dart';
import 'package:golpo_core/golpo_core.dart';

AudioSessionEvent _began(AudioInterruptionType type, {required bool ios}) =>
    toAudioSessionEvent(AudioInterruptionEvent(true, type), ios: ios);

AudioSessionEvent _ended(AudioInterruptionType type, {required bool ios}) =>
    toAudioSessionEvent(AudioInterruptionEvent(false, type), ios: ios);

Matcher _beganAs(InterruptionKind kind) =>
    isA<InterruptionBegan>().having((e) => e.kind, 'kind', kind);

Matcher _endedResuming({required bool resume}) => isA<InterruptionEnded>()
    .having((e) => e.shouldResume, 'shouldResume', resume);

void main() {
  group('interruption events', () {
    test('Android keeps the focus loss kinds', () {
      expect(
        _began(AudioInterruptionType.pause, ios: false),
        _beganAs(InterruptionKind.pause),
      );
      expect(
        _began(AudioInterruptionType.unknown, ios: false),
        _beganAs(InterruptionKind.unknown),
      );
      expect(
        _began(AudioInterruptionType.duck, ios: false),
        _beganAs(InterruptionKind.duck),
      );
      expect(
        _ended(AudioInterruptionType.duck, ios: false),
        _endedResuming(resume: false),
      );
    });

    test('every iOS interruption begins as transient', () {
      expect(
        _began(AudioInterruptionType.unknown, ios: true),
        _beganAs(InterruptionKind.pause),
      );
    });

    test('the end says whether resuming is allowed', () {
      for (final ios in [true, false]) {
        expect(
          _ended(AudioInterruptionType.pause, ios: ios),
          _endedResuming(resume: true),
        );
        expect(
          _ended(AudioInterruptionType.unknown, ios: ios),
          _endedResuming(resume: false),
        );
      }
    });
  });

  group('session configuration', () {
    test('without mixing: playback category, full focus, duck not pause', () {
      final c = spokenAudioSessionConfiguration();
      expect(c.avAudioSessionCategory, AVAudioSessionCategory.playback);
      expect(c.avAudioSessionMode, AVAudioSessionMode.spokenAudio);
      expect(
        c.avAudioSessionCategoryOptions,
        AVAudioSessionCategoryOptions.none,
      );
      expect(c.androidAudioFocusGainType, AndroidAudioFocusGainType.gain);
      expect(c.androidWillPauseWhenDucked, isFalse);
      expect(
        c.androidAudioAttributes?.contentType,
        AndroidAudioContentType.speech,
      );
    });

    test('mixing keeps the playback category and does not stop others', () {
      final c = spokenAudioSessionConfiguration(mixWithOthers: true);
      expect(c.avAudioSessionCategory, AVAudioSessionCategory.playback);
      expect(
        c.avAudioSessionCategoryOptions,
        AVAudioSessionCategoryOptions.mixWithOthers,
      );
      expect(
        c.androidAudioFocusGainType,
        AndroidAudioFocusGainType.gainTransientMayDuck,
      );
    });
  });

  test('configure before the session exists touches no platform', () async {
    var opened = 0;
    final adapter = AudioSessionAdapter(
      ios: false,
      session: () async {
        opened++;
        throw StateError('no platform');
      },
    );
    await adapter.configure(const AudioSessionSettings(mixWithOthers: true));
    expect(opened, 0);
    expect(await adapter.activate(), isFalse);
    expect(opened, 1);
    // A failed open is retried by the next activation.
    expect(await adapter.activate(), isFalse);
    expect(opened, 2);
    await adapter.dispose();
  });
}
