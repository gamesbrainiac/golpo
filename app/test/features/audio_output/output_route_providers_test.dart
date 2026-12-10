import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _settle() async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('outputLabel', () {
    test('names the device and the kind', () {
      expect(
        outputLabel(
          const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
        ),
        'Output: Buds, Bluetooth',
      );
    });

    test('falls back to the kind without a name', () {
      expect(outputLabel(OutputRoute.phoneSpeaker), 'Output: Phone');
      expect(
        outputLabel(const OutputRoute(kind: OutputKind.bluetooth)),
        'Output: Bluetooth',
      );
      expect(
        outputLabel(const OutputRoute(kind: OutputKind.car, name: '  ')),
        'Output: Car',
      );
    });

    test('does not repeat a name equal to the kind', () {
      expect(
        outputLabel(
          const OutputRoute(kind: OutputKind.airPlay, name: 'AirPlay'),
        ),
        'Output: AirPlay',
      );
    });

    test('says when there is no output', () {
      expect(outputLabel(OutputRoute.none), 'Output: none available');
      expect(outputText(OutputRoute.none), 'No output');
    });
  });

  test('every kind has its own icon, name and a label', () {
    final icons = {for (final k in OutputKind.values) outputKindIcon(k)};
    expect(icons.length, OutputKind.values.length);
    expect(outputIcon(OutputRoute.none), Icons.volume_off);
    for (final kind in OutputKind.values) {
      final route = OutputRoute(kind: kind, name: 'Dev');
      expect(outputIcon(route), outputKindIcon(kind));
      expect(outputLabel(route), 'Output: Dev, ${outputKindName(kind)}');
      expect(outputText(route), outputKindName(kind));
    }
  });

  group('outputRouteProvider', () {
    test('is the phone speaker without a platform source', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sub = container.listen(outputRouteProvider, (_, _) {});
      await _settle();
      expect(outputRouteOrDefault(sub.read()), OutputRoute.phoneSpeaker);
    });

    test('follows the source and its changes', () async {
      final source = FakeOutputRouteSource(
        const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
      );
      final container = ProviderContainer(
        overrides: [outputRouteSourceProvider.overrideWithValue(source)],
      );
      addTearDown(container.dispose);
      final seen = <OutputRoute>[];
      container.listen(
        outputRouteProvider,
        (_, next) => seen.add(outputRouteOrDefault(next)),
      );
      await _settle();
      source.route = OutputRoute.phoneSpeaker;
      await _settle();
      source.route = OutputRoute.none;
      await _settle();
      expect(seen.skipWhile((r) => r.kind != OutputKind.bluetooth).toList(), [
        const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
        OutputRoute.phoneSpeaker,
        OutputRoute.none,
      ]);
    });
  });

  test('chapter commands follow the route', () async {
    final source = FakeOutputRouteSource();
    final container = ProviderContainer(
      overrides: [outputRouteSourceProvider.overrideWithValue(source)],
    );
    addTearDown(container.dispose);
    final applied = <bool>[];
    final probe = Provider<void>((ref) {
      syncChapterCommandsWithRoute(
        ref,
        ({required chapterCommands}) => applied.add(chapterCommands),
      );
    });
    container.read(probe);
    await _settle();
    source.route = const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds');
    await _settle();
    source.route = OutputRoute.phoneSpeaker;
    await _settle();
    expect(applied.first, isFalse);
    expect(applied, contains(true));
    expect(applied.last, isFalse);
  });
}
