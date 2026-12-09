// Hostile fixture: pending-fetch
// Scenario: Pending fetch is aborted on timeout
// Expected: when the call times out or is cancelled the host aborts the in-flight fetch and discards its response
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export async function search() {
  const response = await host.fetch('https://allowed.example/never-answers');
  return { items: [], late: response.status };
}
