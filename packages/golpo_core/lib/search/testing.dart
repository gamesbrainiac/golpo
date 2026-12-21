/// TEST SUPPORT ONLY. Fakes for the search interfaces
/// (`import 'package:golpo_core/search/testing.dart';`). Not exported from
/// `golpo_core.dart`; production code must not import it.
library;

import 'dart:async';

import '../src/search/search_connectivity.dart';

/// A [SearchConnectivity] a test flips: setting [isOnline] publishes the
/// change (only when it differs).
final class FakeSearchConnectivity implements SearchConnectivity {
  FakeSearchConnectivity({bool isOnline = true}) : _online = isOnline;

  bool _online;
  final _changes = StreamController<bool>.broadcast(sync: true);

  @override
  bool get isOnline => _online;

  set isOnline(bool value) {
    if (value == _online) return;
    _online = value;
    _changes.add(value);
  }

  @override
  Stream<bool> get changes => _changes.stream;

  /// Closes the change stream.
  Future<void> dispose() => _changes.close();
}
