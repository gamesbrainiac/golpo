// A plugin that declares API 1.2 can pass `preparing` only on rate-limited, with a known stage and a numeric progress.
export function getDownload(kind: number): never {
  // @wrong: is not assignable to type '"queued" | "fetching" | "finalising" | undefined'
  if (kind === 1) throw host.PluginError('rate-limited', 'm', { retryAfterSeconds: 30, preparing: { stage: 'seeding' } });
  // @wrong: is not assignable to type 'number'
  if (kind === 2) throw host.PluginError('rate-limited', 'm', { retryAfterSeconds: 30, preparing: { progress: '42%' } });
  // @wrong: No overload matches this call
  throw host.PluginError('network', 'm', { preparing: { provider: 'TorBox' } });
}
