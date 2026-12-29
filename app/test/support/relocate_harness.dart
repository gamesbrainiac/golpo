import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'library_harness.dart';
import 'library_reveal.dart';
import 'player_harness.dart';
import 'shell_harness.dart';
import 'test_file_system.dart';

/// A [FilePickerGateway] that hands out the paths the test chooses.
final class FakeRelocatePicker implements FilePickerGateway {
  /// The paths the next pick returns; null means the user cancels.
  List<String>? next;

  /// How many times the picker was opened.
  int opened = 0;

  /// How many picks were released (staged copies deleted).
  int released = 0;

  @override
  bool get canPickFolder => false;

  @override
  Future<PickedFiles?> pickFiles({void Function()? onPicked}) async {
    opened++;
    final paths = next;
    next = null;
    if (paths == null) return null;
    return PickedFiles(paths, onRelease: () async => released++);
  }

  @override
  Future<String?> pickFolder({void Function()? onPicked}) async => null;
}

/// Reads the durations the test registered, by file name.
final class _TestReader implements MetadataReader {
  final Map<String, int> seconds = {};

  @override
  Future<AudioMetadata> read(String absolutePath, {AudioFormat? format}) async {
    final name = absolutePath.substring(absolutePath.lastIndexOf('/') + 1);
    final length = seconds[name];
    if (length == null) {
      throw MetadataReadException(MetadataReadErrorKind.corruptFile, name);
    }
    return AudioMetadata(
      format: AudioFormat.fromExtension(name) ?? AudioFormat.mp3,
      duration: Duration(seconds: length),
    );
  }
}

FakeRelocatePicker? _picker;
_TestReader? _reader;

/// The fake picker of the running test.
FakeRelocatePicker get relocatePicker {
  if (_picker == null) {
    _picker = FakeRelocatePicker();
    addTearDown(() => _picker = null);
  }
  return _picker!;
}

_TestReader get _testReader {
  if (_reader == null) {
    _reader = _TestReader();
    addTearDown(() => _reader = null);
  }
  return _reader!;
}

/// The book the missing-file scenarios work on.
const missingBookTitle = 'Dune';

/// The directory the test's picked files live in.
const pickedDirectory = '/picked';

/// Puts an audio file the user could pick on the test file system and
/// returns its path. [seconds] is the duration its tags report; [bytes] its
/// content (an ID3 header by default, which passes the import preflight).
String pickableFile(
  String name, {
  int seconds = 3600,
  List<int>? bytes,
  bool readable = true,
}) {
  final path = '$pickedDirectory/$name';
  testFileSystem.addFileWithBytes(
    path,
    bytes ?? [...'ID3'.codeUnits, for (var i = 3; i < 40; i++) i],
  );
  if (readable) _testReader.seconds[name] = seconds;
  return path;
}

/// The overrides of the relocate flow: the fake picker, an in-memory copy
/// engine and the fake tag reader. A copy that renames a file into a book's
/// directory also marks that file present for the fake existence checker.
List<Override> relocateOverrides() {
  testFileSystem.onRename = (from, to) {
    testPlayer.missingFiles.remove(to.substring(to.lastIndexOf('/') + 1));
  };
  return [
    filePickerGatewayProvider.overrideWithValue(relocatePicker),
    relocateCopyEngineProvider.overrideWithValue(
      InProcessCopyEngine(testFileSystem),
    ),
    relocateMetadataReaderProvider.overrideWithValue(_testReader),
  ];
}

/// Pumps the app with the fake player and the relocate overrides.
Future<void> pumpLibraryForRelocate(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [
    bookLauncherProvider.overrideWithValue(testLauncher),
    ...relocateOverrides(),
  ],
);

/// The library of the missing-file scenarios: "Dune" at 40 percent whose
/// audio file is gone, flagged by the background check on the Library tab.
/// Does nothing when a step already pumped the app.
Future<void> ensureMissingBookLibrary(WidgetTester tester) async {
  if (golpoAppPumped) return;
  await testLibrary.addBook(
    missingBookTitle,
    author: 'Frank Herbert',
    percent: 40,
  );
  deleteFilesOutsideTheApp(['a.mp3']);
  await pumpLibraryForRelocate(tester);
}

/// Marks the files named [names] as deleted outside the app, before the
/// library is pumped (the scan flags the rows).
void deleteFilesOutsideTheApp(Iterable<String> names) {
  testPlayer.missingFiles.addAll(names);
}

/// Opens the actions menu of the row titled [title].
Future<void> openRowActions(WidgetTester tester, String title) async {
  await revealInLibrary(tester, find.byTooltip('Actions for $title'));
  await tester.tap(find.byTooltip('Actions for $title'));
  await tester.pumpAndSettle();
}

/// Chooses "Find the file" in the actions menu of the row [title]; the
/// picker answers with [paths] (null cancels it).
Future<void> chooseLocate(
  WidgetTester tester,
  String title,
  List<String>? paths,
) async {
  relocatePicker.next = paths;
  await openRowActions(tester, title);
  await tester.tap(find.byKey(rowLocateKey));
  await tester.pumpAndSettle();
}

/// Chooses "Remove from library" in the actions menu of the row [title],
/// which opens the delete confirmation.
Future<void> chooseRemove(WidgetTester tester, String title) async {
  await openRowActions(tester, title);
  await tester.tap(find.byKey(rowRemoveKey));
  await tester.pumpAndSettle();
}

/// The text of the snack bar that reports how a relocation ended.
String relocateResultText(WidgetTester tester) {
  final bar = find.byKey(relocateResultKey);
  expect(bar, findsOneWidget);
  return tester
      .widgetList<Text>(find.descendant(of: bar, matching: find.byType(Text)))
      .map((t) => t.data ?? '')
      .join(' ');
}

/// Whether the file [name] of [book] is on the test file system.
bool storedFileExists(LibraryBook book, String name) =>
    testFileSystem.files.contains('$testStorageRoot/Books/${book.id}/$name');

/// Taps the delete confirmation's Delete action.
Future<void> confirmRemoval(WidgetTester tester) async {
  await tester.tap(find.byKey(deleteConfirmKey));
  await tester.pumpAndSettle();
}
