// Hostile fixture: top-level-loop
// Scenario: Top-level code limited at load
// Expected: load fails with plugin-fault reason cpu-limit and the plugin is marked failed to load
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
while (true) { /* top-level infinite loop */ }
export function search() { return { items: [] }; }
