// host.secureStorage is granted by permissions.secureStorage; host.fetch is not (no network domain).
export async function tokens(): Promise<string | null> {
  const stored: string | null = await host.secureStorage.get('accessToken');
  if (stored === null) {
    const written: null = await host.secureStorage.set('accessToken', 'secret');
    void written;
  }
  if (!(await host.secureStorage.get('deviceId'))) {
    await host.secureStorage.set('deviceId', 'device-' + String(Date.now()));
  }
  await host.secureStorage.remove('accessToken');
  try {
    await host.secureStorage.set('refresh_token-1', 'x'.repeat(100));
  } catch (e) {
    if (e instanceof host.PluginError && e.code === 'rate-limited' && e.reason === 'secure-storage-locked') {
      return null;
    }
    throw e;
  }
  return stored;
}
