// Hostile fixture: deep-recursion
// Scenario: Deep recursion is stopped
// Expected: plugin-fault reason memory-limit (stack limit); no native stack overflow
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
function recurse(n) { return recurse(n + 1) + 1; }
export function search() { return recurse(0); }
