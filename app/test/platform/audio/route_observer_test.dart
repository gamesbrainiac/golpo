import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/route_observer.dart';
import 'package:golpo_core/golpo_core.dart';

PlatformOutput _out(String type, [String name = '']) =>
    (type: type, name: name, isOutput: true);

/// The names of audio_session's `AudioDeviceType` values, read from the
/// installed package (the type is experimental, so the app code cannot name
/// it), so a newer audio_session with more types is still covered.
List<String> _installedDeviceTypes() {
  final configFile = File('../.dart_tool/package_config.json');
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  final packages = (config['packages'] as List).cast<Map<String, dynamic>>();
  final entry = packages.firstWhere((p) => p['name'] == 'audio_session');
  final root = configFile.absolute.uri.resolve('${entry['rootUri']}/');
  final source = File.fromUri(root.resolve('lib/src/core.dart'))
      .readAsStringSync();
  final body = RegExp(
    r'enum AudioDeviceType \{(.*?)\n\}',
    dotAll: true,
  ).firstMatch(source)!.group(1)!;
  return RegExp(
    r'^\s*(\w+),',
    multiLine: true,
  ).allMatches(body).map((m) => m.group(1)!).toList();
}

void main() {
  group('outputKindOf', () {
    test('maps the platform types to kinds', () {
      const table = {
        'builtInEarpiece': OutputKind.phoneSpeaker,
        'builtInSpeaker': OutputKind.phoneSpeaker,
        'builtInSpeakerSafe': OutputKind.phoneSpeaker,
        'wiredHeadset': OutputKind.wiredHeadphones,
        'wiredHeadphones': OutputKind.wiredHeadphones,
        'headsetMic': OutputKind.wiredHeadphones,
        'lineAnalog': OutputKind.wiredHeadphones,
        'lineDigital': OutputKind.wiredHeadphones,
        'auxLine': OutputKind.wiredHeadphones,
        'usbAudio': OutputKind.wiredHeadphones,
        'bluetoothSco': OutputKind.bluetooth,
        'bluetoothA2dp': OutputKind.bluetooth,
        'bluetoothLe': OutputKind.bluetooth,
        'hearingAid': OutputKind.bluetooth,
        'carAudio': OutputKind.car,
        'airPlay': OutputKind.airPlay,
      };
      table.forEach((type, kind) {
        expect(outputKindOf(type), kind, reason: type);
      });
    });

    test('every installed device type has a kind and none throws', () {
      final types = _installedDeviceTypes();
      expect(types, containsAll(['unknown', 'bluetoothA2dp', 'airPlay']));
      expect(types.length, greaterThan(30));
      for (final type in types) {
        expect(() => outputKindOf(type), returnsNormally, reason: type);
      }
      expect(outputKindOf('unknown'), OutputKind.unknown);
      expect(outputKindOf('hdmi'), OutputKind.unknown);
      expect(outputKindOf('aTypeFromTheFuture'), OutputKind.unknown);
    });
  });

  group('outputRouteOf', () {
    test('no devices is no output, never an error', () {
      expect(outputRouteOf(const []), OutputRoute.none);
    });

    test('inputs are ignored', () {
      expect(
        outputRouteOf([(type: 'builtInMic', name: 'Mic', isOutput: false)]),
        OutputRoute.none,
      );
    });

    test('Bluetooth beats the speaker and carries its name', () {
      expect(
        outputRouteOf([
          _out('builtInSpeaker', 'Pixel 9'),
          _out('builtInEarpiece', 'Pixel 9'),
          _out('bluetoothA2dp', ' Buds '),
        ]),
        const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
      );
    });

    test('the phone speaker drops the phone model name', () {
      expect(
        outputRouteOf([_out('builtInSpeaker', 'Pixel 9')]),
        OutputRoute.phoneSpeaker,
      );
    });

    test('an empty name is no name and unknown types are unknown', () {
      expect(
        outputRouteOf([_out('bluetoothA2dp')]),
        const OutputRoute(kind: OutputKind.bluetooth),
      );
      expect(
        outputRouteOf([_out('hdmi', 'TV')]),
        const OutputRoute(kind: OutputKind.unknown, name: 'TV'),
      );
    });

    test('wired headphones win over the speaker, a car over Bluetooth', () {
      expect(
        outputRouteOf([_out('builtInSpeaker'), _out('wiredHeadphones', 'H')])
            .kind,
        OutputKind.wiredHeadphones,
      );
      expect(
        outputRouteOf([_out('bluetoothA2dp', 'B'), _out('carAudio', 'Car')])
            .kind,
        OutputKind.car,
      );
    });
  });

  group('AudioSessionRouteSource', () {
    test('touches the platform only when asked', () async {
      var reads = 0;
      var listens = 0;
      final source = AudioSessionRouteSource(
        devices: () async {
          reads++;
          return [_out('builtInSpeaker')];
        },
        deviceChanges: () {
          listens++;
          return const Stream.empty();
        },
      );
      expect((reads, listens), (0, 0));
      expect(await source.current(), OutputRoute.phoneSpeaker);
      expect((reads, listens), (1, 0));
      final sub = source.changes.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      expect(listens, 1);
      await sub.cancel();
      await source.dispose();
    });

    test('publishes each route change once', () async {
      final devices = StreamController<Iterable<PlatformOutput>>();
      final source = AudioSessionRouteSource(
        devices: () async => [_out('builtInSpeaker')],
        deviceChanges: () => devices.stream,
      );
      final seen = <OutputRoute>[];
      final sub = source.changes.listen(seen.add);
      await source.current();
      devices
        ..add([_out('builtInSpeaker')])
        ..add([_out('builtInSpeaker'), _out('bluetoothA2dp', 'Buds')])
        ..add([_out('bluetoothA2dp', 'Buds'), _out('builtInSpeaker')])
        ..add([_out('builtInSpeaker')])
        ..add(const []);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [
        const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
        OutputRoute.phoneSpeaker,
        OutputRoute.none,
      ]);
      await sub.cancel();
      await source.dispose();
      await devices.close();
    });

    test('platform failures never throw', () async {
      final source = AudioSessionRouteSource(
        devices: () async => throw StateError('no platform'),
        deviceChanges: () => throw StateError('no platform'),
      );
      expect(await source.current(), OutputRoute.phoneSpeaker);
      final sub = source.changes.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      await source.dispose();
    });

    test('a failing stream keeps going', () async {
      final devices = StreamController<Iterable<PlatformOutput>>();
      final source = AudioSessionRouteSource(
        devices: () async => [_out('builtInSpeaker')],
        deviceChanges: () => devices.stream,
      );
      final seen = <OutputRoute>[];
      final sub = source.changes.listen(seen.add);
      devices
        ..addError(StateError('boom'))
        ..add([_out('wiredHeadphones', 'H')]);
      await Future<void>.delayed(Duration.zero);
      expect(seen.single.kind, OutputKind.wiredHeadphones);
      await sub.cancel();
      await source.dispose();
      await devices.close();
    });
  });
}
