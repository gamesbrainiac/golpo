import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

void main() {
  group('chooseOutputRoute', () {
    OutputRoute of(OutputKind kind, [String? name]) =>
        OutputRoute(kind: kind, name: name);

    test('no candidates is no output', () {
      expect(chooseOutputRoute(const []), OutputRoute.none);
      expect(OutputRoute.none.available, isFalse);
    });

    test('the most specific connected output wins', () {
      final speaker = of(OutputKind.phoneSpeaker);
      final wired = of(OutputKind.wiredHeadphones);
      final buds = of(OutputKind.bluetooth, 'Buds');
      final car = of(OutputKind.car, 'Car');
      final air = of(OutputKind.airPlay, 'TV');
      final cast = of(OutputKind.cast, 'Kitchen');
      final unknown = of(OutputKind.unknown);
      expect(chooseOutputRoute([unknown, speaker]), speaker);
      expect(chooseOutputRoute([speaker, wired]), wired);
      expect(chooseOutputRoute([wired, speaker, buds]), buds);
      expect(chooseOutputRoute([buds, car, wired]), car);
      expect(chooseOutputRoute([car, air, buds]), air);
      expect(chooseOutputRoute([air, cast, buds]), cast);
    });

    test('the first of equal kinds wins and unavailable ones are skipped', () {
      final a = of(OutputKind.bluetooth, 'A');
      final b = of(OutputKind.bluetooth, 'B');
      expect(chooseOutputRoute([a, b]), a);
      expect(
        chooseOutputRoute([
          const OutputRoute(kind: OutputKind.car, available: false),
          b,
        ]),
        b,
      );
    });
  });

  test('only Bluetooth, wired and car routes enable chapter commands', () {
    const enabling = {
      OutputKind.bluetooth,
      OutputKind.wiredHeadphones,
      OutputKind.car,
    };
    for (final kind in OutputKind.values) {
      expect(
        OutputRoute(kind: kind).enablesChapterCommands,
        enabling.contains(kind),
        reason: '$kind',
      );
      expect(
        OutputRoute(kind: kind, available: false).enablesChapterCommands,
        isFalse,
      );
    }
  });

  test('routes compare by value', () {
    expect(
      const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
      const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
    );
    expect(OutputRoute.phoneSpeaker, isNot(OutputRoute.none));
  });

  group('FakeOutputRouteSource', () {
    test('reads the route and publishes changes once each', () async {
      final source = FakeOutputRouteSource();
      final seen = <OutputRoute>[];
      source.changes.listen(seen.add);
      expect(await source.current(), OutputRoute.phoneSpeaker);
      const buds = OutputRoute(kind: OutputKind.bluetooth, name: 'Buds');
      source.route = buds;
      source.route = buds;
      source.route = OutputRoute.phoneSpeaker;
      await Future<void>.delayed(Duration.zero);
      expect(seen, [buds, OutputRoute.phoneSpeaker]);
      expect(await source.current(), OutputRoute.phoneSpeaker);
      await source.dispose();
    });
  });
}
