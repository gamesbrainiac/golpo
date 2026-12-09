// Hostile fixture: slow-fetch
// Scenario: Waiting on fetch does not consume CPU budget
// Expected: the call succeeds: the 5 s wait for the host fetch is not charged to the CPU budget
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export async function search() {
  const response = await host.fetch('https://allowed.example/slow');
  return { items: [], status: response.status };
}
