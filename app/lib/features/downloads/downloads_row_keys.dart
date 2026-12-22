import 'package:material_ui/material_ui.dart';

/// Key of a row; the value is the entry id.
ValueKey<String> downloadRowKey(String entryId) =>
    ValueKey('download-row:$entryId');

/// Key of a row's progress bar.
ValueKey<String> downloadProgressKey(String entryId) =>
    ValueKey('download-progress:$entryId');

/// Key of a row's control; [action] is `pause`, `resume`, `cancel`, `retry`,
/// `cellular`, `open` or `clear`.
ValueKey<String> downloadControlKey(String entryId, String action) =>
    ValueKey('download-$action:$entryId');
