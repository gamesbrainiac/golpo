// Hostile fixture: infinite-loop
// Scenario: Infinite loop is interrupted
// Expected: host interrupts the call within 3 s: plugin-fault reason cpu-limit
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  while (true) { /* burn CPU */ }
}
