// Hostile fixture: oversized-output
// Scenario: Oversized search result rejected
// Expected: plugin-fault reason output-limit; nothing is partially consumed
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  const items = [];
  for (let i = 0; i < 3; i++) items.push({ title: 'x'.repeat(1024 * 1024) });
  return { items };
}
