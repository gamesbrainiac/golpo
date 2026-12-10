/// The port to the platform's secure store (keychain on iOS, Keystore-backed
/// encrypted preferences on Android; design D6) used by plugin secure
/// storage (task 3.7 of add-plugin-runtime) and, later, by the host's own
/// content keys (`golpo.book.<bookId>.key`, task 4.5).
///
/// This package is pure Dart, so the platform adapter lives in the app
/// (`app/lib/platform/secure_storage/`); tests use
/// [InMemorySecureKeyValueStore], which models the quirks of real
/// keystores (a locked device, an unavailable keystore, an item that can no
/// longer be decrypted, a store that cannot list its keys).
library;

/// Why a secure-store operation failed. Carries no detail on purpose: no
/// key, value or platform message ever reaches an exception.
enum SecureStoreFailure {
  /// The keystore cannot be used at all (missing entitlement, broken
  /// Keystore, a platform error the adapter does not recognise).
  unavailable,

  /// The item is protected until the device is unlocked (iOS before the
  /// first unlock after a restart; an Android key that needs the user).
  /// Retrying later may succeed.
  locked,

  /// The item exists but can no longer be decrypted (a restore onto other
  /// hardware, a Keystore key that was invalidated). Only [read] reports
  /// it; the item can still be overwritten and deleted.
  corrupt,
}

/// A failed secure-store operation.
final class SecureStoreException implements Exception {
  const SecureStoreException(this.failure);

  final SecureStoreFailure failure;

  /// Names only the failure kind.
  @override
  String toString() => 'SecureStoreException(${failure.name})';
}

/// The platform secure store: string values under string keys.
///
/// Every method throws only [SecureStoreException]. Implementations must
/// never put a key's value into an exception, a log or `toString`.
abstract interface class SecureKeyValueStore {
  /// The value under [key], or null when there is none. Throws
  /// [SecureStoreFailure.corrupt] for an item that exists but cannot be
  /// decrypted.
  Future<String?> read(String key);

  /// Stores [value] under [key], replacing any value (also a corrupt one).
  Future<void> write(String key, String value);

  /// Removes [key]. Removing an absent or corrupt item succeeds.
  Future<void> delete(String key);

  /// Every key that starts with [prefix], or null when this store cannot
  /// list its keys reliably. Never returns values.
  Future<Set<String>?> keysWithPrefix(String prefix);
}

/// Operations of a [SecureKeyValueStore], for scripting failures in
/// [InMemorySecureKeyValueStore].
enum SecureStoreOperation { read, write, delete, list }

/// An in-memory [SecureKeyValueStore] for tests, with keystore quirks:
///
/// * [failure]: every operation fails with it while set (a locked device,
///   an unavailable keystore);
/// * [failNext]: the next operation of a kind fails once;
/// * [corrupt]: an existing item reads as [SecureStoreFailure.corrupt]
///   until it is overwritten or deleted, and makes listing fail with
///   `corrupt` when [listingFailsOnCorrupt] (as Android's `readAll` does);
/// * [canList]: false makes [keysWithPrefix] return null.
///
/// [delay] lets tests interleave concurrent operations.
final class InMemorySecureKeyValueStore implements SecureKeyValueStore {
  InMemorySecureKeyValueStore({
    this.canList = true,
    this.listingFailsOnCorrupt = true,
  });

  final Map<String, String> _items = {};
  final Set<String> _corrupt = {};
  final Map<SecureStoreOperation, List<SecureStoreFailure>> _scripted = {};

  /// Whether [keysWithPrefix] can list.
  bool canList;

  /// Whether listing fails while any listed item is corrupt.
  bool listingFailsOnCorrupt;

  /// When set, every operation fails with it.
  SecureStoreFailure? failure;

  /// Awaited at the start of every operation.
  Future<void> Function()? delay;

  /// Every operation performed, in order, as `op key` (values never).
  final List<String> journal = [];

  /// A copy of the stored items (corrupt ones included, with the value they
  /// had when they were corrupted).
  Map<String, String> get items => Map.unmodifiable(_items);

  /// Makes the next [operation] fail with [failure] (queued per kind).
  void failNext(SecureStoreOperation operation, SecureStoreFailure failure) =>
      _scripted.putIfAbsent(operation, () => []).add(failure);

  /// Marks the existing item [key] as undecryptable.
  void corrupt(String key) {
    if (!_items.containsKey(key)) {
      throw StateError('no item to corrupt');
    }
    _corrupt.add(key);
  }

  /// Puts [value] under [key] directly (bypassing failures and the
  /// journal), for test setup.
  void seed(String key, String value) {
    _items[key] = value;
    _corrupt.remove(key);
  }

  Future<void> _enter(SecureStoreOperation op, String key) async {
    journal.add('${op.name} $key');
    final wait = delay;
    if (wait != null) await wait();
    final scripted = _scripted[op];
    if (scripted != null && scripted.isNotEmpty) {
      throw SecureStoreException(scripted.removeAt(0));
    }
    final f = failure;
    if (f != null) throw SecureStoreException(f);
  }

  @override
  Future<String?> read(String key) async {
    await _enter(SecureStoreOperation.read, key);
    if (_corrupt.contains(key)) {
      throw const SecureStoreException(SecureStoreFailure.corrupt);
    }
    return _items[key];
  }

  @override
  Future<void> write(String key, String value) async {
    await _enter(SecureStoreOperation.write, key);
    _items[key] = value;
    _corrupt.remove(key);
  }

  @override
  Future<void> delete(String key) async {
    await _enter(SecureStoreOperation.delete, key);
    _items.remove(key);
    _corrupt.remove(key);
  }

  @override
  Future<Set<String>?> keysWithPrefix(String prefix) async {
    await _enter(SecureStoreOperation.list, prefix);
    if (!canList) return null;
    final keys = {
      for (final k in _items.keys)
        if (k.startsWith(prefix)) k,
    };
    if (listingFailsOnCorrupt && _corrupt.isNotEmpty) {
      throw const SecureStoreException(SecureStoreFailure.corrupt);
    }
    return keys;
  }

  /// Never shows a value.
  @override
  String toString() => 'InMemorySecureKeyValueStore(${_items.length} items)';
}
