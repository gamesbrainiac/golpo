@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// Which format a linked document has (add-playback task 7.26).
void main() {
  String of(String? name, String? type) =>
      DocumentFormat.of(displayName: name, mimeType: type);

  test('the name or the type is enough, and together they must agree', () {
    expect(of('Dune.M4B', null), 'm4b');
    expect(of('Dune.m4b', 'application/octet-stream'), 'm4b');
    expect(of('Dune', 'audio/mpeg'), 'mp3');
    expect(of(null, 'Audio/X-M4B; charset=binary'), 'm4b');
    expect(of('Dune.m4b', 'audio/mp4'), 'm4b');
    expect(of('Dune.opus', 'audio/ogg'), 'opus');
  });

  test('neither, or two different ones, is no format', () {
    expect(of(null, null), '');
    expect(of('Dune', ''), '');
    expect(of('Dune', 'audio/*'), '');
    expect(of('Dune', 'audio/x-something'), '');
    expect(of('Dune.mp3', 'audio/mp4'), '');
    expect(of('Dune.mp3', 'text/plain'), '');
    expect(of('Dune.m4b', 'audio/x-something'), '');
  });

  test('the end of a title is no extension', () {
    expect(of('Chapter 1. Loomings', null), '');
    expect(of('Chapter 1. Loomings', 'audio/mpeg'), 'mp3');
  });

  test('a format the receiver cannot play keeps its name', () {
    expect(of('Dune.wma', 'audio/x-ms-wma'), 'wma');
    expect(of('Dune', 'audio/x-ms-wma'), 'wma');
    const playable = CastReceiverFormats.defaultMediaReceiver;
    expect(playable.contentTypes.containsKey('wma'), isFalse);
  });

  test('every type it knows is served as itself', () {
    const playable = CastReceiverFormats.defaultMediaReceiver;
    for (final MapEntry(key: extension, value: type)
        in playable.contentTypes.entries) {
      expect(of('a.$extension', type), extension);
      expect(playable.contentTypes[of(null, type)], type);
    }
  });
}
