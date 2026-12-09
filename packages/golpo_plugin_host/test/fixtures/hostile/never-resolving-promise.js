// Hostile fixture: never-resolving-promise
// Scenario: Never-resolving promise times out
// Expected: after 30 s the call fails with plugin-fault reason timeout
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function getDetails() {
  return new Promise(() => { /* never settles */ });
}
