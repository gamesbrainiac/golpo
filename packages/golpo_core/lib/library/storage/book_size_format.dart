/// The one place that turns a byte count into the text shown for storage.
library;

const _kb = 1024;
const _mb = 1024 * 1024;
const _gb = 1024 * 1024 * 1024;

/// A size as "512 B", "12 KB", "50 MB" or "2.01 GB".
///
/// Units are binary (1 KB is 1024 bytes), matching what the device's own
/// storage screen reports. Values are rounded to two decimals with trailing
/// zeros dropped ("50 MB", not "50.00 MB"). A negative count reads as 0 B.
String formatBookSize(int bytes) {
  if (bytes < _kb) return '${bytes < 0 ? 0 : bytes} B';
  if (bytes < _mb) return '${_trim(bytes / _kb)} KB';
  if (bytes < _gb) return '${_trim(bytes / _mb)} MB';
  return '${_trim(bytes / _gb)} GB';
}

String _trim(double value) {
  var text = value.toStringAsFixed(2);
  if (text.contains('.')) {
    text = text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  return text;
}
