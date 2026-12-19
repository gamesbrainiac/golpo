// Hostile fixture: remote-module-load
// Scenario: Dynamic code from the network is not loadable
// Expected: module loading is unavailable and the attempt throws
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export async function search() {
  const text = await host.fetch('https://allowed.example/code.js').then((r) => (typeof r.text === 'function' ? r.text() : r.body));
  const url = 'data:text/javascript,' + encodeURIComponent(text);
  let outcome = 'loaded';
  try { await import(url); } catch (e) { outcome = e.name; }
  return { items: [], outcome };
}
