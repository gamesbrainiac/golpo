/// TEST SUPPORT ONLY. An in-memory [WatchedFolderSource] whose files the test
/// adds, grows and removes. Each file may be backed by a real path to import.
library;

import '../import/import_models.dart';
import '../watch/watched_folder.dart';

final class FakeWatchedFolder implements WatchedFolderSource {
  FakeWatchedFolder({this.removable = true});

  /// Whether [removeSource] deletes the file (iOS) or not (Android tree).
  bool removable;

  /// When set, [list] throws it.
  WatchedFolderException? failure;

  /// Calls to [list].
  int listings = 0;

  final Map<String, WatchedFile> _files = {};
  final Map<String, String> _backing = {};

  /// Adds or replaces [name]; [path] is the file the import copies.
  void put(String name, {required int size, int? modifiedAtMs, String? path}) {
    _files[name] = WatchedFile(
      name: name,
      location: 'fake://$name',
      sizeBytes: size,
      modifiedAtMs: modifiedAtMs ?? size,
    );
    if (path != null) _backing[name] = path;
  }

  /// Changes the listed size of [name] (it keeps its backing file).
  void resize(String name, int size) {
    final f = _files[name];
    if (f == null) return;
    _files[name] = WatchedFile(
      name: name,
      location: f.location,
      sizeBytes: size,
      modifiedAtMs: size,
    );
  }

  int? sizeOf(String name) => _files[name]?.sizeBytes;

  void remove(String name) => _files.remove(name);

  bool contains(String name) => _files.containsKey(name);

  /// Names of the files removed after an import.
  final List<String> removed = [];

  @override
  Future<List<WatchedFile>> list() async {
    listings++;
    final f = failure;
    if (f != null) throw f;
    return List.of(_files.values);
  }

  @override
  ImportRequest requestFor(WatchedFile file) =>
      ImportRequest(sourcePaths: [_backing[file.name] ?? file.location]);

  @override
  Future<bool> removeSource(WatchedFile file) async {
    if (!removable) return false;
    removed.add(file.name);
    _files.remove(file.name);
    return true;
  }
}
