/// Files other apps share with Golpo or open with it (task 2.13, add-library
/// design L9): the port the platform side fills, the type check and a fake.
library;

/// A file another app handed to Golpo: the sender's temporary read permission
/// covers [uri] while the app runs; Golpo copies it once and never keeps the
/// permission.
final class IncomingFile {
  const IncomingFile({required this.uri, this.mimeType});

  /// The document reference (an Android `content:` URI).
  final String uri;

  /// The type the sender declared for the share or open, if any.
  final String? mimeType;

  @override
  bool operator ==(Object other) =>
      other is IncomingFile && other.uri == uri && other.mimeType == mimeType;

  @override
  int get hashCode => Object.hash(uri, mimeType);

  @override
  String toString() => 'IncomingFile($uri)';
}

/// The platform's source of shared and opened files. The real one is the
/// activity's method channel (Android); tests use `FakeIncomingFiles`.
abstract interface class IncomingFilesPort {
  /// The files that arrived before Dart listened (the launching intent), once.
  /// After this call new arrivals come through [arrivals].
  Future<List<IncomingFile>> takeInitial();

  /// Files that arrive while the app runs (a share or open-in into the
  /// running app).
  Stream<List<IncomingFile>> get arrivals;
}

/// A port that never delivers anything (platforms without share handling).
final class NoIncomingFiles implements IncomingFilesPort {
  const NoIncomingFiles();

  @override
  Future<List<IncomingFile>> takeInitial() async => const [];

  @override
  Stream<List<IncomingFile>> get arrivals => const Stream.empty();
}
