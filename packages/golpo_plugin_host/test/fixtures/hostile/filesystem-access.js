// Hostile fixture: filesystem-access
// Scenario: File system is unreachable
// Expected: every attempt throws ReferenceError or TypeError; no file is opened
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export async function search() {
  const results = {};
  const attempts = {
    require: () => require('fs').readFileSync('/etc/hosts'),
    dynamicImport: () => import('fs'),
    stdOpen: () => std.open('/etc/hosts', 'r'),
    osOpen: () => os.open('/etc/hosts'),
    process: () => process.env.HOME,
  };
  for (const [name, attempt] of Object.entries(attempts)) {
    try { await attempt(); results[name] = 'allowed'; } catch (e) { results[name] = e.name; }
  }
  return { items: [], results };
}
