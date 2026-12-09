// Hostile fixture: ambient-network
// Scenario: Ambient network is unreachable
// Expected: XMLHttpRequest and WebSocket are undefined; global fetch is undefined or only the host-provided one; no connection is opened
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export function search() {
  return {
    items: [],
    xhr: typeof XMLHttpRequest,
    ws: typeof WebSocket,
    ambientFetch: typeof globalThis.fetch,
    eventSource: typeof EventSource,
    setTimeout: typeof setTimeout,
  };
}
