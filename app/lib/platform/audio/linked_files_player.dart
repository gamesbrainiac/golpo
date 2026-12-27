import 'package:flutter/services.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/documents/method_channel_document_access.dart';
import 'package:just_audio/just_audio.dart';

/// Whether [location] is the address of a linked file on iOS (add-library
/// design L11): `bookmark:<id>` or `bookmark:<id>/<path>`.
bool isBookmarkAddress(String location) => location.startsWith('bookmark:');

/// The files of a player's list, found and kept readable by the Swift side.
final class HeldFiles {
  /// Creates the answer of [LinkedPlaybackFiles.hold].
  const HeldFiles(this.handle, this.paths);

  /// Gives the access back: [LinkedPlaybackFiles.release].
  final int handle;

  /// Where each file is now, in the order asked; null for one that cannot be
  /// played (gone, access removed, or only in iCloud).
  ///
  /// NEVER log, show or store a path: it names the person's own folders, and
  /// it is right only until the file moves.
  final List<String?> paths;
}

/// Finds linked files for the player and keeps access to them.
abstract interface class LinkedPlaybackFiles {
  /// Finds [addresses] and begins access to them, which lasts until
  /// [release]. Never downloads a file.
  Future<HeldFiles> hold(List<String> addresses);

  /// Ends the access of one [hold]; twice is harmless.
  Future<void> release(int handle);
}

/// [LinkedPlaybackFiles] over the `documents` channel of iOS
/// (`LinkedDocuments.hold`).
final class ChannelLinkedPlaybackFiles implements LinkedPlaybackFiles {
  /// Creates the adapter.
  const ChannelLinkedPlaybackFiles();

  static const _channel = MethodChannel(documentsChannelName);

  @override
  Future<HeldFiles> hold(List<String> addresses) async {
    final answer = await _channel.invokeMapMethod<String, Object?>('hold', {
      'uris': addresses,
    });
    return HeldFiles((answer!['handle']! as num).toInt(), [
      for (final file in answer['files']! as List<Object?>)
        (file! as Map)['path'] as String?,
    ]);
  }

  @override
  Future<void> release(int handle) =>
      _channel.invokeMethod<void>('close', {'handle': handle});
}

/// The iOS player for books that may be linked: it opens a `bookmark:`
/// address, which AVPlayer does not know, as the file it stands for.
///
/// **Access.** iOS lets the app read such a file only between
/// `startAccessingSecurityScopedResource` and its stop. Access to every
/// linked file of a list begins before the list is given to [_player], since
/// AVPlayer opens the later ones only when it gets there, in the background
/// too, and ends exactly once:
///
/// - when the next list is loaded (the player has let go of this one),
/// - when loading fails,
/// - on [stop] and [dispose], after the player stopped,
/// - at once, when the list was replaced or stopped while its files were
///   still being looked for.
///
/// If the app is killed the system ends it.
///
/// A file that cannot be played keeps its address, which fails to load when
/// the player gets there: `JustAudioBackend` reports a missing file, as for a
/// `content:` address on Android. Lists without a linked file pass straight
/// through.
final class LinkedFilesPlayer implements AudioPlayerPort {
  /// Wraps the real player.
  LinkedFilesPlayer(
    this._player, {
    this._files = const ChannelLinkedPlaybackFiles(),
  });

  final AudioPlayerPort _player;
  final LinkedPlaybackFiles _files;

  /// Counts the lists: each [setSources], [stop] and [dispose] starts one.
  int _list = 0;

  /// What is held now, and for which list.
  final List<({int list, int handle})> _held = [];

  /// The list whose files are being looked for; the player still has the
  /// previous one, so a play request has to wait.
  int? _finding;
  bool _playWhenFound = false;

  @override
  Stream<PlayerEvent> get playerEventStream => _player.playerEventStream;

  @override
  PlaybackEvent get playbackEvent => _player.playbackEvent;

  @override
  bool get playing => _player.playing || _playWhenFound;

  @override
  Duration get position => _player.position;

  @override
  bool get supportsBoost => _player.supportsBoost;

  @override
  Future<Duration?> setSources(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
  }) async {
    final list = ++_list;
    var found = paths;
    if (paths.any(isBookmarkAddress)) {
      _finding = list;
      if (_player.playing) {
        // Asked to play the new list: the old one must not sound meanwhile.
        _playWhenFound = true;
        await _player.pause();
      }
      found = await _find(paths, list);
      if (list != _list) {
        throw PlayerInterruptedException('Loading interrupted');
      }
    }
    _finding = null;
    final play = _playWhenFound;
    _playWhenFound = false;
    try {
      final loading = _player.setSources(
        found,
        initialIndex: initialIndex,
        initialPosition: initialPosition,
      );
      if (play) _player.play();
      final duration = await loading;
      await _release(before: list);
      return duration;
    } on Object {
      await _release(before: list + 1);
      rethrow;
    }
  }

  @override
  Future<void> addSources(List<String> paths) async {
    final list = _list;
    final found = await _find(paths, list);
    if (list == _list) await _player.addSources(found);
  }

  @override
  Future<void> replaceSourceAt(int index, String path) async {
    final list = _list;
    final found = await _find([path], list);
    if (list == _list) await _player.replaceSourceAt(index, found.single);
  }

  /// [paths] with each address replaced by its file, held for [list].
  Future<List<String>> _find(List<String> paths, int list) async {
    final addresses = paths.where(isBookmarkAddress).toList();
    if (addresses.isEmpty) return paths;
    final HeldFiles held;
    try {
      held = await _files.hold(addresses);
    } on Object {
      return paths; // Nothing is held, and nothing linked will load.
    }
    if (list != _list) {
      await _give(held.handle);
      return paths;
    }
    _held.add((list: list, handle: held.handle));
    final files = held.paths.iterator;
    return [
      for (final path in paths)
        if (isBookmarkAddress(path) && files.moveNext())
          files.current ?? path
        else
          path,
    ];
  }

  /// Gives back what was held for the lists before [before].
  Future<void> _release({required int before}) async {
    final done = [
      for (final h in _held)
        if (h.list < before) h.handle,
    ];
    // First, so that nothing is given back twice.
    _held.removeWhere((h) => h.list < before);
    for (final handle in done) {
      await _give(handle);
    }
  }

  Future<void> _give(int handle) async {
    try {
      await _files.release(handle);
    } on Object {
      // The Swift side is gone, and its access with it.
    }
  }

  @override
  void play() {
    if (_finding == _list) {
      _playWhenFound = true;
    } else {
      _player.play();
    }
  }

  @override
  Future<void> pause() {
    _playWhenFound = false;
    return _player.pause();
  }

  @override
  Future<void> seek(Duration position, {required int index}) =>
      _player.seek(position, index: index);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setBoostGain(double decibels) => _player.setBoostGain(decibels);

  @override
  Future<void> stop() => _end(_player.stop);

  @override
  Future<void> dispose() => _end(_player.dispose);

  Future<void> _end(Future<void> Function() end) async {
    final list = ++_list;
    _playWhenFound = false;
    try {
      await end();
    } finally {
      await _release(before: list);
    }
  }
}
