// Hostile fixture: log-flood
// Scenario: Log is bounded
// Expected: only the most recent 1000 entries are kept; log storage stops growing
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  for (let i = 0; i < 5000; i++) host.log.info('entry ' + i);
  return { items: [] };
}
