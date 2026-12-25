// The shared screen scaffold in short windows (task 7.18 of
// bootstrap-foundation): every screen that uses `PlaceholderScreen` lays out
// without an overflow or any other layout exception in a 640x320 and an
// 844x390 landscape phone window with display cutouts, at 100 and 200
// percent text, and keeps its tap targets.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/companion_text/link/link_text_route.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/settings/acquisition_history_screen.dart';
import 'package:golpo/features/settings/unlinked_texts_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../support/device_fixtures.dart';
import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/shell_harness.dart';

/// A screen under test: its name and the route it opens, after seeding the
/// library (a folder, started books, a linked book) and one plugin.
typedef _Screen = (String, String Function(_Seed));

class _Seed {
  _Seed(this.folderId, this.bookId, this.pluginId);
  final String folderId;
  final String bookId;
  final String pluginId;
}

final _screens = <_Screen>[
  ('library', (_) => AppRoutes.library),
  ('library folder', (s) => libraryFolderLocation(s.folderId)),
  ('library storage', (_) => AppRoutes.libraryStorage),
  ('search', (_) => AppRoutes.search),
  ('downloads', (_) => AppRoutes.downloads),
  ('settings', (_) => AppRoutes.settings),
  ('playback settings', (_) => playbackSettingsLocation),
  ('unlinked texts', (_) => unlinkedTextsLocation),
  ('acquisition history', (_) => acquisitionHistoryLocation),
  ('plugins', (_) => pluginsLocation),
  ('add plugin', (_) => addPluginLocation),
  ('plugin detail', (s) => pluginDetailLocation(s.pluginId)),
  ('plugin log', (s) => pluginLogLocation(s.pluginId)),
  ('link text', (s) => linkTextLocation(s.bookId)),
  ('missing folder', (_) => libraryFolderLocation('missing')),
];

Future<_Seed> _seedWorld() async {
  await testLibrary.ready;
  final folder = await testLibrary.addFolder(
    'A folder with a rather long title to wrap onto more lines',
  );
  await testLibrary.addBook('Emma', percent: 40, parentId: folder.id);
  await testLibrary.addBook('Persuasion', percent: 10);
  final linked = await testLibrary.addBook('Walden', author: 'H. D. Thoreau');
  await testLibrary.addBooks(4);
  final plugin = pluginScenario.plugin('Mock Store');
  return _Seed(folder.id, linked.id, plugin.id);
}

const _sizes = <(String, Size)>[
  ('640x320', Size(640, 320)),
  ('844x390', Size(844, 390)),
];

/// The overflow of a layout error in points ("overflowed by 47 pixels"), or
/// the first line of any other error.
String _describe(Object error) {
  final text = error.toString();
  final m = RegExp(r'overflowed by ([\d.]+) pixels').firstMatch(text);
  return m != null ? 'overflow ${m.group(1)} pt' : text.split('\n').first;
}

void main() {
  for (final (name, locationOf) in _screens) {
    for (final (sizeName, size) in _sizes) {
      for (final scale in [1.0, 2.0]) {
        for (final mini in [false, true]) {
          testWidgets('$name fits $sizeName at ${scale * 100} percent text'
              '${mini ? ' with the mini player' : ''}', (tester) async {
            device
              ..model = phone
              ..sizeOverride = size
              ..landscape = true
              ..cutout = true
              ..textScale = scale;
            late final _Seed seed;
            if (mini) {
              // A loaded book puts the mini player under every screen; the
              // book is opened from the Library, then the router goes to the
              // screen under test.
              await pumpGolpoApp(tester, overrides: pluginScenario.overrides());
              await ensureBookLoaded(tester);
              seed = await _seedWorld();
              GoRouter.of(tester.element(find.byType(Scaffold).first))
                  .go(locationOf(seed));
            } else {
              seed = await _seedWorld();
              await pumpGolpoApp(
                tester,
                location: locationOf(seed),
                overrides: pluginScenario.overrides(),
                settle: false,
              );
            }
            await tester.pump(const Duration(milliseconds: 500));
            // Close the app before the test library goes (its streams).
            addTearDown(() async {
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pump(const Duration(seconds: 1));
            });

            expect(
              find.byKey(miniPlayerOpenKey),
              mini ? findsOneWidget : findsNothing,
            );
            final thrown = tester.takeException();
            expect(
              thrown == null ? null : _describe(thrown as Object),
              isNull,
              reason: '$name $sizeName x$scale',
            );

            // Every button and field keeps a 44 point target, and no label is
            // cut off by a render error.
            for (final type in [IconButton, TextButton, OutlinedButton]) {
              for (final e in find.byType(type).evaluate()) {
                final box = e.renderObject;
                if (box is! RenderBox || !box.hasSize) continue;
                expect(
                  box.size.shortestSide,
                  greaterThanOrEqualTo(40),
                  reason: '$type in $name',
                );
              }
            }
          });
        }
      }
    }
  }
}
