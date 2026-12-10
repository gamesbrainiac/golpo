// Hostile fixture: abuse-top-level-loop
// Scenario: Top-level code limited at load
// Expected: every call fails because loading fails: plugin-fault reason cpu-limit during the load, runtime discarded, nothing hangs
var started = true;
while (true) { /* top-level infinite loop */ }
export function search() { return { items: [] }; }
export function getDetails() { return { ok: true }; }
