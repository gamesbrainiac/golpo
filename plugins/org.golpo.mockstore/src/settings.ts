// The user's settings of the mock store plugin, read live from host.settings. Entry points read only what they need.
// REF-513 owns the quality setting and the defaults check; search needs the marketplace only.
const MARKETPLACES = ['us', 'uk', 'de'];
const DEFAULT_MARKETPLACE = 'us';

/** The marketplace setting (us, uk or de); the declared default when the value is anything else. */
export async function marketplace(): Promise<string> {
  const value = await host.settings.get('marketplace');
  return typeof value === 'string' && MARKETPLACES.includes(value) ? value : DEFAULT_MARKETPLACE;
}
