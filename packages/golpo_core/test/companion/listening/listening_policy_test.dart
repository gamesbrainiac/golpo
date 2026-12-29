// When Golpo listens and when it leaves it out (LOC-503).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// Everything speaks for listening.
ListeningFacts _facts({
  bool enabled = true,
  bool foreground = true,
  bool textShown = true,
  bool hasAudio = true,
  bool hasText = true,
  bool? playing,
  bool sleepTimer = false,
  bool? wholeBookOff = false,
  bool onDevice = true,
  bool fileUnsuitable = false,
  Duration windowLength = const Duration(seconds: 15),
  bool triedHere = false,
  SpeechSupport? support = SpeechSupport.ready,
  bool? hasEstimate = true,
  bool? pointNear = false,
  DeviceLoad? load = const DeviceLoad(),
}) => ListeningFacts(
  enabled: enabled,
  foreground: foreground,
  textShown: textShown,
  hasAudio: hasAudio,
  hasText: hasText,
  playing: playing,
  sleepTimer: sleepTimer,
  wholeBookOff: wholeBookOff,
  onDevice: onDevice,
  fileUnsuitable: fileUnsuitable,
  windowLength: windowLength,
  triedHere: triedHere,
  support: support,
  hasEstimate: hasEstimate,
  pointNear: pointNear,
  load: load,
);

void main() {
  test('listens when nothing speaks against it', () {
    for (final trigger in ListeningTrigger.values) {
      expect(ListeningPolicy.skip(trigger, _facts()), isNull);
    }
  });

  final reasons = <ListeningSkip, ListeningFacts>{
    ListeningSkip.switchedOff: _facts(enabled: false),
    ListeningSkip.inBackground: _facts(foreground: false),
    ListeningSkip.textHidden: _facts(textShown: false),
    ListeningSkip.noAudio: _facts(hasAudio: false),
    ListeningSkip.noText: _facts(hasText: false),
    ListeningSkip.wholeBookOff: _facts(wholeBookOff: true),
    ListeningSkip.audioNotOnDevice: _facts(onDevice: false),
    ListeningSkip.fileUnsuitable: _facts(fileUnsuitable: true),
    ListeningSkip.tooLittleAudio: _facts(windowLength: Duration.zero),
    ListeningSkip.deviceUnsupported: _facts(
      support: SpeechSupport.deviceUnsupported,
    ),
    ListeningSkip.languageUnsupported: _facts(
      support: SpeechSupport.languageUnsupported,
    ),
    ListeningSkip.needsDownload: _facts(support: SpeechSupport.needsDownload),
    ListeningSkip.needsPermission: _facts(
      support: SpeechSupport.needsPermission,
    ),
    ListeningSkip.permissionRefused: _facts(
      support: SpeechSupport.permissionRefused,
    ),
    ListeningSkip.microphoneRisk: _facts(support: SpeechSupport.microphoneRisk),
    ListeningSkip.sleepTimer: _facts(sleepTimer: true),
    ListeningSkip.alreadyTried: _facts(triedHere: true),
    ListeningSkip.noEstimate: _facts(hasEstimate: false),
    ListeningSkip.pointNear: _facts(pointNear: true),
    ListeningSkip.lowPower: _facts(load: const DeviceLoad(lowPower: true)),
    ListeningSkip.hot: _facts(load: const DeviceLoad(hot: true)),
  };

  test('every reason is covered here', () {
    expect({
      ...reasons.keys,
      ListeningSkip.pressedAgain,
    }, ListeningSkip.values.toSet());
  });

  for (final MapEntry(key: reason, value: facts) in reasons.entries) {
    test('${reason.name} stops everything', () {
      for (final trigger in ListeningTrigger.values) {
        expect(ListeningPolicy.skip(trigger, facts), reason);
      }
    });
  }

  test('play and pause count only while they still hold', () {
    for (final playing in [true, false]) {
      final facts = _facts(playing: playing);
      expect(
        ListeningPolicy.skip(ListeningTrigger.play, facts),
        playing ? isNull : ListeningSkip.pressedAgain,
      );
      expect(
        ListeningPolicy.skip(ListeningTrigger.pause, facts),
        playing ? ListeningSkip.pressedAgain : isNull,
      );
      expect(ListeningPolicy.skip(ListeningTrigger.textOpened, facts), isNull);
    }
  });

  test('under 8 seconds nothing is recognised', () {
    ListeningSkip? at(int ms) => ListeningPolicy.skip(
      ListeningTrigger.pause,
      _facts(windowLength: Duration(milliseconds: ms)),
    );
    expect(at(8000), isNull);
    expect(at(7999), ListeningSkip.tooLittleAudio);
  });

  test('a near point is sure also where nothing could be recognised, and '
      'before that is known nothing else decides', () {
    for (final (near, skip) in [
      (true, ListeningSkip.pointNear),
      (null, null),
    ]) {
      for (final facts in [
        _facts(pointNear: near, onDevice: false),
        _facts(pointNear: near, fileUnsuitable: true),
        _facts(pointNear: near, windowLength: Duration.zero),
        _facts(pointNear: near, triedHere: true),
        _facts(pointNear: near, load: const DeviceLoad(lowPower: true)),
        _facts(pointNear: near, load: const DeviceLoad(hot: true)),
      ]) {
        expect(ListeningPolicy.skip(ListeningTrigger.play, facts), skip);
      }
    }
  });

  test('what is not known yet does not decide', () {
    final facts = _facts(
      support: null,
      wholeBookOff: null,
      hasEstimate: null,
      pointNear: null,
      load: null,
    );
    expect(ListeningPolicy.skip(ListeningTrigger.pause, facts), isNull);
  });
}
