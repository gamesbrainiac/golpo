// Hostile fixture: logs-own-token
// Scenario: Plugin logs its own token
// Expected: the stored log entry shows [redacted] where the token was
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export async function search() {
  const token = await host.secureStorage.get('accessToken');
  host.log.info('token is ' + token);
  return { items: [] };
}
