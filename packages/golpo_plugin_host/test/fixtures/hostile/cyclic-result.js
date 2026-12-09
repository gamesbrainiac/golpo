// Hostile fixture: cyclic-result
// Scenario: Cyclic result rejected
// Expected: plugin-fault reason invalid-output
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  const result = { items: [] };
  result.self = result;
  return result;
}
