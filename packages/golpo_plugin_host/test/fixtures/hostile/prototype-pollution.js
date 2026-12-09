// Hostile fixture: prototype-pollution
// Scenario: Prototype pollution stays contained
// Expected: search returns normally; the pollution stays inside this plugin runtime
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
Object.prototype.polluted = true;
Array.prototype.polluted = true;
export function search() { return { items: [], polluted: ({}).polluted === true }; }
