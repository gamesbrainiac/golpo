// Hostile fixture: deep-nesting
// Scenario: Deeply nested object rejected
// Expected: plugin-fault reason output-limit without exhausting host memory
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  let value = { leaf: true };
  for (let i = 0; i < 1000; i++) value = { child: value };
  return { items: [value] };
}
