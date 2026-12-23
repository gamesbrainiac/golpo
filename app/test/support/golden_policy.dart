import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Where goldens are compared. The golden PNGs are recorded on macOS and
/// checked on macOS (the lead gate); other hosts render text and edges
/// differently (Linux: about 2% of pixels), so there the comparison is
/// skipped, loudly and once per test file, not loosened with a tolerance.
/// Everything else in a golden test (semantics, sizes, overflow checks,
/// pumps) still runs, and `--update-goldens` still writes files.
GoldenFileComparator goldenComparatorFor({
  required bool isMacOS,
  required GoldenFileComparator real,
  void Function(String line)? log,
  String hostName = 'this host',
}) {
  if (isMacOS) return real;
  return _SkippingComparator(real, log ?? print, hostName);
}

/// Installs the comparator for the current platform (see
/// [goldenComparatorFor]); called from `flutter_test_config.dart`.
void installGoldenPolicy({
  bool? isMacOS,
  void Function(String line)? log,
  String? hostName,
}) {
  goldenFileComparator = goldenComparatorFor(
    isMacOS: isMacOS ?? Platform.isMacOS,
    real: goldenFileComparator,
    log: log,
    hostName: hostName ?? Platform.operatingSystem,
  );
}

/// Whether [comparator] skips comparisons (for tests of the choice).
bool skipsGoldenComparison(GoldenFileComparator comparator) =>
    comparator is _SkippingComparator;

final class _SkippingComparator extends GoldenFileComparator {
  _SkippingComparator(this._real, this._log, this._hostName);

  final GoldenFileComparator _real;
  final void Function(String line) _log;
  final String _hostName;
  bool _announced = false;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    if (!_announced) {
      _announced = true;
      _log(
        'goldens: comparison skipped on $_hostName '
        '(recorded and checked on macOS)',
      );
    }
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) =>
      _real.update(golden, imageBytes);

  @override
  Uri getTestUri(Uri key, int? version) => _real.getTestUri(key, version);
}
