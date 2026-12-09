// Hostile fixture: throws-error
// Scenario: Uncaught exception becomes a plugin fault
// Expected: plugin-fault reason exception; other plugins keep working; used five times to trigger suspension
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  throw new Error('boom');
}
