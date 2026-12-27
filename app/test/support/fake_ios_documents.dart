import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart' hide Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/documents/ios_document_picker.dart';
import 'package:golpo/platform/documents/method_channel_document_access.dart';

typedef _OpenC = Int32 Function(Pointer<Uint8>, Int32);
typedef _OpenDart = int Function(Pointer<Uint8>, int);
typedef _CloseC = Int32 Function(Int32);
typedef _CloseDart = int Function(int);
typedef _MallocC = Pointer<Uint8> Function(Size);
typedef _MallocDart = Pointer<Uint8> Function(int);
typedef _FreeC = Void Function(Pointer<Uint8>);
typedef _FreeDart = void Function(Pointer<Uint8>);

final _libc = DynamicLibrary.process();
final _open = _libc.lookupFunction<_OpenC, _OpenDart>('open');
final _close = _libc.lookupFunction<_CloseC, _CloseDart>('close');
final _malloc = _libc.lookupFunction<_MallocC, _MallocDart>('malloc');
final _free = _libc.lookupFunction<_FreeC, _FreeDart>('free');

/// Answers the two iOS document channels on the host with real files: the
/// addresses, answers and error codes of `DocumentsChannel.swift` and
/// `DocumentPicker.swift`. A "bookmark" is a path; like a real one it follows
/// a file that was moved (below its first folder, found by its content).
final class FakeIosDocuments {
  final Map<String, (String path, List<int>? content)> _kept = {};
  final Map<int, int> _opened = {};
  int _next = 1;

  /// Files opened and not closed.
  int get openFiles => _opened.length;

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void install() {
    TestWidgetsFlutterBinding.ensureInitialized();
    _messenger
      ..setMockMethodCallHandler(
        const MethodChannel(documentsChannelName),
        (call) async => _documents(call),
      )
      ..setMockMethodCallHandler(
        const MethodChannel(documentPickerChannelName),
        (call) async => _link(call),
      );
  }

  void uninstall() {
    _messenger
      ..setMockMethodCallHandler(
        const MethodChannel(documentsChannelName),
        null,
      )
      ..setMockMethodCallHandler(
        const MethodChannel(documentPickerChannelName),
        null,
      );
  }

  Object? _link(MethodCall call) {
    expect(call.method, 'linkForTest');
    final args = call.arguments as Map;
    final path = args['path'] as String;
    final folder = args['folder'] as bool;
    final id = '00000000-0000-4000-8000-${'${_next++}'.padLeft(12, '0')}';
    _kept['bookmark:$id'] = (
      path,
      folder ? null : File(path).readAsBytesSync(),
    );
    return [
      {
        'uri': 'bookmark:$id',
        'displayName': path.split('/').last,
        if (!folder) 'size': File(path).lengthSync(),
      },
    ];
  }

  String _pathOf(String uri) {
    final slash = uri.indexOf('/');
    final grant = slash < 0 ? uri : uri.substring(0, slash);
    final kept = _kept[grant];
    if (kept == null) throw PlatformException(code: 'revoked');
    var path = kept.$1;
    final content = kept.$2;
    if (content != null && !File(path).existsSync()) {
      final found = [
        for (final f in File(path).parent.listSync(recursive: true))
          if (f is File && listEquals(f.readAsBytesSync(), content)) f.path,
      ];
      if (found.isEmpty) throw PlatformException(code: 'notFound');
      path = found.single;
      _kept[grant] = (path, content);
    }
    return slash < 0
        ? path
        : '$path/${uri.substring(slash + 1).split('/').map(Uri.decodeComponent).join('/')}';
  }

  Map<String, Object?> _info(String uri, String path) {
    final stat = FileStat.statSync(path);
    if (stat.type == FileSystemEntityType.notFound) {
      throw PlatformException(code: 'notFound');
    }
    return {
      'uri': uri,
      'displayName': path.split('/').last,
      if (stat.type == FileSystemEntityType.file) 'size': stat.size,
      'lastModified': stat.modified.millisecondsSinceEpoch,
    };
  }

  Object? _documents(MethodCall call) {
    final args = call.arguments as Map? ?? const <Object?, Object?>{};
    switch (call.method) {
      case 'persistedGrants':
        return [
          for (final uri in _kept.keys) {'uri': uri, 'persistedAtMs': 1},
        ];
      case 'platformGrantLimit':
        return 1000000;
      case 'takeGrant':
        _pathOf(args['uri'] as String);
        return null;
      case 'releaseGrant':
        _kept.remove(args['uri']);
        return null;
      case 'stat':
        return [
          for (final uri in (args['uris'] as List).cast<String>())
            () {
              try {
                return _info(uri, _pathOf(uri));
              } on PlatformException catch (e) {
                return {'uri': uri, 'error': e.code};
              }
            }(),
        ];
      case 'listTree':
        final tree = args['treeUri'] as String;
        final root = _pathOf(tree);
        final found = Directory(root).listSync(recursive: true)
          ..sort((a, b) => a.path.compareTo(b.path));
        return [
          for (final entry in found)
            {
              ..._info(
                '$tree/${entry.path.substring(root.length + 1).split('/').map(Uri.encodeComponent).join('/')}',
                entry.path,
              ),
              'relativePath': entry.path.substring(root.length + 1),
              'isDirectory': entry is Directory,
            },
        ];
      case 'open':
        final path = _pathOf(args['uri'] as String);
        final name = [...utf8.encode(path), 0];
        final c = _malloc(name.length)
          ..asTypedList(name.length).setAll(0, name);
        final fd = _open(c, 0);
        _free(c);
        if (fd < 0) throw PlatformException(code: 'notFound');
        _opened[fd] = fd;
        return {'handle': fd, 'fd': fd, 'size': File(path).lengthSync()};
      case 'close':
        final fd = _opened.remove(args['handle']);
        if (fd != null) _close(fd);
        return null;
    }
    throw MissingPluginException('${call.method} is not answered on iOS');
  }
}
