// Hostile fixture: allocation-bomb
// Scenario: Unbounded allocation is stopped
// Expected: plugin-fault reason memory-limit; the runtime is disposed and the app process survives
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  const hoard = [];
  while (true) { hoard.push('x'.repeat(1024 * 1024) + hoard.length); }
}
