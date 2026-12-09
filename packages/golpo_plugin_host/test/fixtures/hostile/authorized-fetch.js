// Hostile fixture: authorized-fetch
// Scenario: Host fetch logging omits authorization
// Expected: the host fetch log entry shows URL and status with the Authorization header value as [redacted]
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export async function search() {
  const response = await host.fetch('https://allowed.example/api', {
    headers: { Authorization: 'Bearer tok-secret-123' },
  });
  return { items: [], status: response.status };
}
