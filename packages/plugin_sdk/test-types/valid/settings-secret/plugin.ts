// With API 1.1, `host.settings.secret(key)` resolves to the stored string or null; the 1.0 members are still there.
export async function readKey(): Promise<string> {
  const key: string | null = await host.settings.secret('torboxApiKey');
  const route = await host.settings.get('downloadRoute');
  const all = await host.settings.all();
  return `${key ?? ''}${String(route)}${String(Object.keys(all).length)}`;
}
