// Hostile fixture: prototype-pollution-probe
// Scenario: Prototype pollution stays contained
// Expected: search returns {polluted: false} and the host-provided results carry no "polluted" property
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  return { items: [], polluted: 'polluted' in {}, inArray: 'polluted' in [], hostObject: 'polluted' in (globalThis.host ?? {}) };
}
