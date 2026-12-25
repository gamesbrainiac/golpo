// A plugin that declares API 1.1 cannot pass `preparing`: the error names the member and API 1.2. A 1.2 plugin cannot
// pass an unknown stage, a progress that is not a number, or `preparing` on a code other than rate-limited.
export function getDownload(): never {
  // The 1.1 options still work.
  if (Math.random() > 2) throw host.PluginError('rate-limited', 'busy', { retryAfterSeconds: 30 });
  // @wrong: NotInApiMinor<"preparing", "1.2", "1.1">
  throw host.PluginError('rate-limited', 'Preparing', { retryAfterSeconds: 30, preparing: { provider: 'TorBox' } });
}
