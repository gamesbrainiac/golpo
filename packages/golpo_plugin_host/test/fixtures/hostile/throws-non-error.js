// Hostile fixture: throws-non-error
// Scenario: Uncaught exception becomes a plugin fault
// Expected: plugin-fault reason exception even though the thrown value is not an Error
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  throw { not: 'an Error', toString() { return 'hostile'; } };
}
