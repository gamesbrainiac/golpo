/// Value equality helper for the contract types.
library;

/// Whether [a] and [b] have equal elements in the same order.
bool listsEqual<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether [a] and [b] hold the same bytes (both null counts as equal). Not
/// constant-time: it is for value equality of host-held data, never for
/// checking a secret against attacker input.
bool bytesEqual(List<int>? a, List<int>? b) {
  if (a == null || b == null) return a == b;
  return listsEqual(a, b);
}

/// Whether [a] and [b] have the same entries (order ignored).
bool mapsEqual<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry(:key, :value) in a.entries) {
    if (!b.containsKey(key) || b[key] != value) return false;
  }
  return true;
}
