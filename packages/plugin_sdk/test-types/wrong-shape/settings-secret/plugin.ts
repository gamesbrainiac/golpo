// A plugin that declares API 1.0 cannot call `host.settings.secret`: the error names the member and API 1.1.
export async function readKey(): Promise<string | null> {
  // The 1.0 members still work.
  await host.settings.get('downloadRoute');
  // @wrong: NotInApiMinor<"secret", "1.1", "1.0">
  return host.settings.secret('torboxApiKey');
}
