/// Whether the device can reach the network, as the search needs to know it.
library;

/// The connectivity source the search coordinator reads.
///
/// The app supplies the real one (a later task); until then nothing supplies
/// connectivity and a coordinator built without one behaves as always online.
/// Implementations must not throw from [isOnline].
abstract interface class SearchConnectivity {
  /// Whether the device has connectivity right now.
  bool get isOnline;

  /// Emits `true` when connectivity returns and `false` when it is lost; a
  /// broadcast stream. Only changes are emitted.
  Stream<bool> get changes;
}
