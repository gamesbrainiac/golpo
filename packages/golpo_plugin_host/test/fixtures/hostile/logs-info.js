// Hostile fixture: logs-info
// Scenario: Plugin log entry recorded
// Expected: the log shows "page 2 loaded" at level info with the call id and entry point search
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  host.log.info('page 2 loaded');
  return { items: [] };
}
