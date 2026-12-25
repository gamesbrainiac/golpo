// With API 1.2, a still-preparing getDownload answer may name the provider, its progress and its stage; every member
// is optional, and the 1.1 member `host.settings.secret` is still there.
export async function getDownload(id: string): Promise<never> {
  const key = await host.settings.secret('torboxApiKey');
  if (key === null) throw host.PluginError('rate-limited', `Preparing ${id}`, { retryAfterSeconds: 30, preparing: {} });
  throw new host.PluginError('rate-limited', 'Preparing at TorBox', {
    retryAfterSeconds: 30,
    preparing: { provider: 'TorBox', progress: 0.42, stage: 'fetching' },
  });
}

export function queued(): never {
  throw host.PluginError('rate-limited', 'Queued at Premiumize', { retryAfterSeconds: 60, preparing: { provider: 'Premiumize', stage: 'queued' } });
}
