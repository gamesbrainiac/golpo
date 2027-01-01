// Fakes for the Backup section of Settings (add-library task 1.13).
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/backup/backup_file_picker.dart';
import 'package:golpo/features/settings/backup/backup_gateway.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/platform/share/share_service.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_section.dart';
import 'shell_harness.dart';

/// A share service that records what it was given.
class FakeShareService implements ShareService {
  FakeShareService({this.outcome = ShareOutcome.shared, this.available = true});

  ShareOutcome outcome;

  @override
  bool available;

  /// (path, mimeType, subject) of each share.
  final List<(String, String, String)> shared = [];

  @override
  Future<ShareOutcome> shareFile(
    String path, {
    required String mimeType,
    required String subject,
  }) async {
    shared.add((path, mimeType, subject));
    return outcome;
  }
}

/// A picker that returns [path], or null for a cancel.
class FakeBackupFilePicker implements BackupFilePicker {
  FakeBackupFilePicker(this.path);

  String? path;
  int picks = 0;
  int released = 0;

  @override
  Future<PickedBackup?> pick() async {
    picks++;
    final p = path;
    if (p == null) return null;
    return PickedBackup(p, onRelease: () async => released++);
  }
}

/// A gateway with scripted answers; the export and import wait for
/// [gate] when it is set, so a test can tap twice while one runs.
class FakeBackupGateway implements BackupGateway {
  int items = 2;
  BackupPreview preview = const BackupPreviewReady(books: 3, folders: 1);
  BackupExportResult exportResult = BackupExported(
    path: '/cache/golpo-share/backup.zip',
    sizeBytes: 10,
    createdAt: DateTime.utc(2026, 12, 22),
    includedSections: const ['library'],
    skippedSections: const [],
    itemCount: 3,
    bookCount: 3,
    coverCount: 0,
  );
  BackupImportResult? importResult;
  Future<void>? gate;
  int exports = 0;
  final List<BackupImportMode> imports = [];

  @override
  Future<int> libraryItemCount() async => items;

  @override
  Future<BackupExportResult> export(String directory) async {
    exports++;
    await gate;
    return exportResult;
  }

  @override
  Future<BackupPreview> inspect(String path) async => preview;

  @override
  Future<BackupImportResult> import(String path, BackupImportMode mode) async {
    imports.add(mode);
    await gate;
    return importResult ?? importedResult(mode);
  }
}

/// A finished import of three books.
BackupImported importedResult(
  BackupImportMode mode, {
  int already = 0,
  List<BackupImportNotice> notices = const [],
  List<BackupSkippedSection> skipped = const [],
}) => BackupImported(
  mode: mode,
  formatVersion: 1,
  foldersRestored: 1,
  restoredBookIds: const ['a', 'b', 'c'],
  booksAlreadyInLibrary: already,
  reconnectedBookIds: const ['a'],
  missingBookIds: const ['b', 'c'],
  partsReconnected: 1,
  partsMissing: 2,
  progressRestored: 3,
  settingsRestored: 4,
  coversRestored: 0,
  restoredSections: const [],
  skippedSections: skipped,
  notices: notices,
);

/// The overrides that put the fakes under the app.
List<Override> backupOverrides({
  required FakeShareService share,
  required FakeBackupGateway gateway,
  required FakeBackupFilePicker picker,
}) => [
  shareServiceProvider.overrideWithValue(share),
  shareStagingProvider.overrideWithValue(const _NoStaging()),
  backupGatewayProvider.overrideWithValue(gateway),
  backupFilePickerProvider.overrideWithValue(picker),
];

/// Staging with no disk behind it (real file I/O never completes inside
/// `testWidgets`).
class _NoStaging extends ShareStaging {
  const _NoStaging() : super(_dir);

  static Future<String> _dir() async => '/cache/golpo-share';

  @override
  Future<String> prepare() async => '/cache/golpo-share';

  @override
  Future<void> sweep() async {}
}

/// The fakes of the running scenario, created on first use.
class BackupScenario {
  final share = FakeShareService();
  final gateway = FakeBackupGateway();
  final picker = FakeBackupFilePicker('/cache/picked.zip');
}

BackupScenario? _scenario;

/// The backup fakes of the running scenario; reset when the test ends.
BackupScenario get backupScenario {
  if (_scenario == null) {
    _scenario = BackupScenario();
    addTearDown(() => _scenario = null);
  }
  return _scenario!;
}

/// Opens Settings, Backup with the scenario's fakes unless the app is up already.
Future<void> ensureBackupSettings(WidgetTester tester) async {
  if (golpoAppPumped) return;
  final s = backupScenario;
  await pumpGolpoApp(
    tester,
    location: AppRoutes.settings,
    overrides: backupOverrides(
      share: s.share,
      gateway: s.gateway,
      picker: s.picker,
    ),
  );
  await openSettingsSection(tester, SettingsSection.backup);
}

/// Scrolls the open page of Settings until [finder] is built, then brings it on screen.
Future<void> revealInSettings(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  // Near the top, so what an action shows below it is built too.
  await Scrollable.ensureVisible(tester.element(finder.first), alignment: 0.2);
  await tester.pumpAndSettle();
}
