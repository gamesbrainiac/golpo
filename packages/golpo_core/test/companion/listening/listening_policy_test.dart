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
  bool playing = false,
  bool sleepTimer = false,
  bool busy = false,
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
  busy: busy,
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

  final always = <ListeningSkip, ListeningFacts>{
    ListeningSkip.switchedOff: _facts(enabled: false),
    ListeningSkip.inBackground: _facts(foreground: false),
    ListeningSkip.textHidden: _facts(textShown: false),
    ListeningSkip.noAudio: _facts(hasAudio: false),
    ListeningSkip.noText: _facts(hasText: false),
    ListeningSkip.busy: _facts(busy: true),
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
  };
  final savesWork = <ListeningSkip, ListeningFacts>{
    ListeningSkip.sleepTimer: _facts(sleepTimer: true),
    ListeningSkip.alreadyTried: _facts(triedHere: true),
    ListeningSkip.noEstimate: _facts(hasEstimate: false),
    ListeningSkip.pointNear: _facts(pointNear: true),
    ListeningSkip.lowPower: _facts(load: const DeviceLoad(lowPower: true)),
    ListeningSkip.hot: _facts(load: const DeviceLoad(hot: true)),
  };

  test('every reason is covered here', () {
    expect({
      ...always.keys,
      ...savesWork.keys,
      ListeningSkip.notPaused,
    }, ListeningSkip.values.toSet());
  });

  for (final MapEntry(key: reason, value: facts) in always.entries) {
    test('${reason.name} stops everything', () {
      for (final trigger in ListeningTrigger.values) {
        expect(ListeningPolicy.skip(trigger, facts), reason);
      }
    });
  }

  for (final MapEntry(key: reason, value: facts) in savesWork.entries) {
    test('${reason.name} stops what starts by itself, not a request', () {
      expect(ListeningPolicy.skip(ListeningTrigger.pause, facts), reason);
      expect(ListeningPolicy.skip(ListeningTrigger.textOpened, facts), reason);
      expect(ListeningPolicy.skip(ListeningTrigger.request, facts), isNull);
    });
  }

  test('playing stops only what a pause started', () {
    final facts = _facts(playing: true);
    expect(
      ListeningPolicy.skip(ListeningTrigger.pause, facts),
      ListeningSkip.notPaused,
    );
    expect(ListeningPolicy.skip(ListeningTrigger.textOpened, facts), isNull);
    expect(ListeningPolicy.skip(ListeningTrigger.request, facts), isNull);
  });

  test('under 8 seconds nothing starts by itself, a request takes 3', () {
    ListeningSkip? at(ListeningTrigger trigger, int ms) => ListeningPolicy.skip(
      trigger,
      _facts(windowLength: Duration(milliseconds: ms)),
    );
    expect(at(ListeningTrigger.pause, 8000), isNull);
    expect(at(ListeningTrigger.pause, 7999), ListeningSkip.tooLittleAudio);
    expect(at(ListeningTrigger.request, 3000), isNull);
    expect(at(ListeningTrigger.request, 2999), ListeningSkip.tooLittleAudio);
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
