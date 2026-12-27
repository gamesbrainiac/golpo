import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/linked_pick.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo/platform/documents/ios_document_picker.dart';
import 'package:golpo/platform/documents/ios_linking.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:path/path.dart' as p;

/// Files chosen in the system picker, readable as plain file paths.
///
/// On Android and iOS the picker plugin copies each chosen document into the
/// app's cache first, so [paths] are cache copies. Whoever imported them MUST
/// call [release] afterwards (also when the import failed or was cancelled),
/// which deletes the copies.
class PickedFiles {
  PickedFiles(
    List<String> paths, {
    this._onRelease,
    List<LinkedSource> linked = const [],
    List<String> lostAccess = const [],
  }) : paths = List.unmodifiable(paths),
       linked = List.unmodifiable(linked),
       lostAccess = List.unmodifiable(lostAccess);

  /// Files picked to be linked in place: nothing is copied, each
  /// source holds a persisted read grant.
  PickedFiles.linked(
    List<LinkedSource> linked, {
    List<String> lostAccess = const [],
  }) : this(const [], linked: linked, lostAccess: lostAccess);

  /// Absolute paths of the chosen files, in the order they were chosen.
  /// Empty for a linked pick.
  final List<String> paths;

  /// The chosen documents to link in place; empty when files are copied.
  final List<LinkedSource> linked;

  /// Names of picked files whose read permission could not be kept; they are
  /// not added and the summary says why.
  final List<String> lostAccess;

  final Future<void> Function()? _onRelease;
  bool _released = false;

  /// Deletes the staged copies. Safe to call more than once.
  Future<void> release() async {
    if (_released) return;
    _released = true;
    await _onRelease?.call();
  }
}

/// The system file picker, behind an interface so tests use a fake.
abstract interface class FilePickerGateway {
  /// Whether [pickFolder] gives a directory the app can traverse as a path.
  ///
  /// On Android and iOS the "path" is the address of a linked folder
  /// (`content://...`, `bookmark:...`), which the import reads through
  /// `DocumentAccess`. False where a folder can be neither read nor linked.
  bool get canPickFolder;

  /// Opens the picker for one or more audio files. Null when the user
  /// cancelled. Throws when the picker could not be opened.
  ///
  /// [onPicked] is called the moment the system picker has closed with a
  /// choice, before the work that follows (checking the read grants), so the
  /// caller can show progress meanwhile. Never called when the user backed
  /// out.
  Future<PickedFiles?> pickFiles({void Function()? onPicked});

  /// Opens the folder picker. Null when the user cancelled. [onPicked] as for
  /// [pickFiles].
  Future<String?> pickFolder({void Function()? onPicked});
}

/// The platform family the picker is asked on; a seam so tests can check
/// each one's choices on any host.
enum PickerPlatform {
  android,
  ios,
  desktop,
  other;

  /// The platform the app runs on.
  static PickerPlatform get current => Platform.isAndroid
      ? android
      : Platform.isIOS
      ? ios
      : Platform.isMacOS || Platform.isLinux || Platform.isWindows
      ? desktop
      : other;
}

/// The [FilePickerGateway] on the `file_picker` plugin (MIT).
///
/// Android uses the Storage Access Framework (no storage permission is
/// requested) and iOS the document picker. Files are listed with the
/// "any file" filter and checked by the import preflight: a filter by
/// extension would hide `.m4b` and `.opus` files on devices whose MIME tables
/// do not know them.
///
/// With a [documentAccess] on Android files are linked, not copied: the picker
/// gets a lifetime grant and does not copy to its cache (design L1). iOS links
/// with a [documentAccess] and an [iosPicker]: the plugin's own picker always
/// copies there, so Golpo opens the system's picker itself (design L11).
class PluginFilePickerGateway implements FilePickerGateway {
  PluginFilePickerGateway({
    this.documentAccess,
    this.iosPicker,
    PickerPlatform? platform,
    this.pickTree,
  }) : platform = platform ?? PickerPlatform.current;

  /// Where the app runs.
  final PickerPlatform platform;

  /// Opens the system folder picker (asking for a lifetime grant when its
  /// argument is true). Replaced in tests; the plugin's directory picker by
  /// default.
  final Future<Uri?> Function(bool android)? pickTree;

  /// The platform documents; null where files are copied.
  final DocumentAccess? documentAccess;

  /// The linking picker of iOS; null with `iosLinkingEnabled` off, and files
  /// are copied then.
  final IosDocumentPicker? iosPicker;

  /// The same system picker, but handing out copies: for "Find the file" of a
  /// book whose audio Golpo stores itself.
  PluginFilePickerGateway get copying =>
      PluginFilePickerGateway(platform: platform);

  bool get _linksOnIos =>
      platform == PickerPlatform.ios &&
      documentAccess != null &&
      iosPicker != null;

  /// Desktop platforms give a real directory path. Android gives a
  /// `content://` tree URI that is linked in place under one persisted grant
  /// (design L8), iOS a `bookmark:` address (design L11). Without its linking
  /// picker iOS stays Files-only: the plugin hands out a security-scoped URL
  /// it does not open for reading.
  @override
  bool get canPickFolder =>
      platform == PickerPlatform.desktop ||
      (platform == PickerPlatform.android && documentAccess != null) ||
      _linksOnIos;

  @override
  Future<PickedFiles?> pickFiles({void Function()? onPicked}) async {
    final access = documentAccess;
    if (access != null && platform == PickerPlatform.android) {
      return _pickLinked(access, onPicked);
    }
    if (_linksOnIos) return _pickLinkedOnIos(onPicked);
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Choose audio files',
    );
    final paths = <String>[
      for (final file in picked)
        if (file.path != null) file.path!,
    ];
    if (paths.isEmpty) return null;
    onPicked?.call();
    return PickedFiles(paths, onRelease: () => _deleteStaged(paths));
  }

  /// `FileType.any` is what makes the system picker use
  /// `ACTION_OPEN_DOCUMENT`, whose grants can be kept; an audio filter would
  /// use `ACTION_GET_CONTENT`, whose grants cannot.
  Future<PickedFiles?> _pickLinked(
    DocumentAccess access,
    void Function()? onPicked,
  ) async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Choose audio files',
      type: FileType.any,
      androidOptions: const FilePickerAndroidOptions(
        safOptions: AndroidSAFOptions(
          grant: AndroidSAFGrant.lifetime,
          persistGrant: true,
          copyToCache: false,
        ),
      ),
    );
    if (picked.isEmpty) return null;
    // The system picker is closed; the grant check below is Golpo's own work.
    onPicked?.call();
    final sources = [
      for (final file in picked)
        LinkedSource(
          documentUri: file.uri.toString(),
          displayName: file.name,
          grantUri: file.uri.toString(),
          sizeBytes: file.lengthSync(),
        ),
    ];
    final secured = await secureGrants(sources, access);
    return PickedFiles.linked(secured.kept, lostAccess: secured.lost);
  }

  Future<PickedFiles?> _pickLinkedOnIos(void Function()? onPicked) async {
    final picked = await iosPicker!.pickFiles(onPicked: onPicked);
    if (picked == null) return null;
    final secured = await secureGrants([
      for (final file in picked)
        if (file.uri case final uri?)
          LinkedSource(
            documentUri: uri,
            displayName: file.displayName,
            grantUri: uri,
            sizeBytes: file.sizeBytes,
          ),
    ], documentAccess!);
    return PickedFiles.linked(
      secured.kept,
      lostAccess: [
        for (final file in picked)
          if (file.uri == null) file.displayName,
        ...secured.lost,
      ],
    );
  }

  /// On desktop the folder's path; on iOS its `bookmark:` address; on Android
  /// the `content://` tree URI,
  /// whose read grant is persisted (the plugin asks for it; it is checked
  /// here and asked for again when the system does not hold it). Null when
  /// the user cancelled. Throws when the grant could not be kept.
  @override
  Future<String?> pickFolder({void Function()? onPicked}) async {
    if (_linksOnIos) {
      final folder = await iosPicker!.pickFolder(onPicked: onPicked);
      if (folder == null) return null;
      return folder.uri ??
          (throw StateError('Golpo could not keep access to the folder.'));
    }
    final access = documentAccess;
    final android = access != null && platform == PickerPlatform.android;
    final uri = await (pickTree ?? _pickDirectory)(android);
    if (uri == null) return null;
    if (!android) {
      if (uri.scheme != 'file') return null;
      onPicked?.call();
      return uri.toFilePath();
    }
    onPicked?.call();
    final tree = uri.toString();
    var held = await _holds(access, tree);
    if (!held) {
      try {
        await access.takeGrant(tree);
      } on DocumentException {
        // Checked below: the grant is not there.
      }
      held = await _holds(access, tree);
    }
    if (!held) {
      throw StateError('Golpo could not keep access to the folder.');
    }
    return tree;
  }

  Future<bool> _holds(DocumentAccess access, String tree) async =>
      {for (final g in await access.persistedGrants()) g.uri}.contains(tree);

  Future<Uri?> _pickDirectory(bool android) => FilePicker.pickDirectory(
    dialogTitle: 'Choose a folder of audio files',
    androidOptions: android
        ? const FilePickerAndroidOptions(
            safOptions: AndroidSAFOptions(
              grant: AndroidSAFGrant.lifetime,
              persistGrant: true,
              copyToCache: false,
            ),
          )
        : const AndroidOptions(),
  );

  Future<void> _deleteStaged(List<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
        // Android stages each file in `cache/file_picker/<uuid>/`.
        final dir = file.parent;
        if (p.basename(dir.parent.path) == 'file_picker' &&
            await dir.exists()) {
          await dir.delete();
        }
      } on FileSystemException {
        // Best effort; the plugin's own cache sweep below catches the rest.
      }
    }
    try {
      await FilePicker.clearTemporaryFiles();
    } on Object {
      // Not supported on every platform; nothing else to do.
    }
  }
}

/// The picker the app uses. Overridden in tests with a fake.
final filePickerGatewayProvider = Provider<FilePickerGateway>((ref) {
  final linksOnIos = Platform.isIOS && ref.watch(iosLinkingEnabledProvider);
  return PluginFilePickerGateway(
    documentAccess: Platform.isAndroid || linksOnIos
        ? ref.read(documentAccessProvider)
        : null,
    iosPicker: linksOnIos ? IosDocumentPicker() : null,
  );
});

/// The picker that never links, for "Find the file" of a copied book: its
/// files come back as copies into Golpo's storage.
final copyingFilePickerGatewayProvider = Provider<FilePickerGateway>((ref) {
  final gateway = ref.watch(filePickerGatewayProvider);
  return gateway is PluginFilePickerGateway ? gateway.copying : gateway;
});
