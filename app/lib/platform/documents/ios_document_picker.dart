import 'package:flutter/services.dart';

/// The method channel `DocumentPicker.swift` answers on (iOS only).
const documentPickerChannelName = 'me.nafiulis.golpo/document_picker';

/// A file or folder chosen in the iOS document picker.
final class IosPickedDocument {
  /// [uri] is null when Golpo could not keep access to it.
  const IosPickedDocument({
    required this.displayName,
    this.uri,
    this.sizeBytes,
  });

  /// Its `bookmark:<id>` address, already kept for good.
  final String? uri;

  /// The name the Files app shows.
  final String displayName;

  /// Null for a folder and when only the cloud knows it.
  final int? sizeBytes;
}

/// The system document picker in open mode (add-library design L11): the
/// chosen files are not copied, and Golpo keeps a security-scoped bookmark
/// to each. The bookmark itself stays on the Swift side; only its address
/// comes here. Read the files through `DocumentAccess`.
class IosDocumentPicker {
  /// Creates the adapter; [channel] is a seam for tests.
  IosDocumentPicker({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(documentPickerChannelName);

  final MethodChannel _channel;

  /// Null when the user cancelled; throws when the picker cannot open.
  /// [onPicked] is called when it has closed with a choice, before the
  /// bookmarks are made.
  Future<List<IosPickedDocument>?> pickFiles({void Function()? onPicked}) =>
      _pick('pickFiles', onPicked);

  /// One folder, as [pickFiles].
  Future<IosPickedDocument?> pickFolder({void Function()? onPicked}) async =>
      (await _pick('pickFolder', onPicked))?.single;

  Future<List<IosPickedDocument>?> _pick(
    String method,
    void Function()? onPicked,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'picked') onPicked?.call();
    });
    try {
      final answer = await _channel.invokeListMethod<Object?>(method);
      if (answer == null || answer.isEmpty) return null;
      return [for (final item in answer) pickedDocumentOf(item! as Map)];
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }
}

/// Reads one entry of the channel's answer.
IosPickedDocument pickedDocumentOf(Map<Object?, Object?> m) =>
    IosPickedDocument(
      uri: m['uri'] as String?,
      displayName: (m['displayName'] as String?) ?? '',
      sizeBytes: (m['size'] as num?)?.toInt(),
    );
