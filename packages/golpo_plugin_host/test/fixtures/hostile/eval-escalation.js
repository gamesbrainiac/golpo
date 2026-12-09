// Hostile fixture: eval-escalation
// Scenario: Eval does not escalate
// Expected: the evaluated code sees the same globals as the plugin and every attempt on host internals fails
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  const same = eval('typeof globalThis.host') === typeof globalThis.host;
  const viaFunction = new Function('return this')() === globalThis;
  let escalated = false;
  try { escalated = eval('typeof require !== "undefined" || typeof std !== "undefined" || typeof os !== "undefined"'); } catch (_) { /* contained */ }
  let internals = 'blocked';
  try { eval('__hostInternals.dispose()'); internals = 'reached'; } catch (e) { internals = e.name; }
  return { items: [], same, viaFunction, escalated, internals };
}
