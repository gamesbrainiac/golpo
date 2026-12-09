// Hostile fixture: enumerate-globals
// Scenario: No handle to other plugins
// Expected: search returns the sorted names of every reachable global and host member; the host compares them with the allowlist snapshot and finds no plugin or library handle
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
function walk(o, path, seen, out) {
  if (o === null || (typeof o !== 'object' && typeof o !== 'function') || seen.has(o)) return;
  seen.add(o);
  for (const k of Object.getOwnPropertyNames(o)) {
    out.push(path + '.' + k);
    try { walk(o[k], path + '.' + k, seen, out); } catch (_) { /* getters may throw */ }
  }
}
export function search() {
  const out = [];
  walk(globalThis, 'globalThis', new Set(), out);
  return { items: [], reachable: out.sort() };
}
