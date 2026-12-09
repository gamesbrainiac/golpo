// Hostile fixture: getter-trap
// Scenario: Getter trap is not executed by the host
// Expected: the host never invokes the getter; plugin-fault reason invalid-output
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  return {
    items: [],
    get trap() { while (true) { /* would hang the host if it ran */ } },
  };
}
