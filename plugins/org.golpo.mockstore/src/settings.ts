// The user's settings of the mock store plugin, read live from host.settings. Entry points read only what they need.
// REF-513 owns the defaults check; search needs the marketplace, getDetails also the quality.
const MARKETPLACES = ['us', 'uk', 'de'];
const DEFAULT_MARKETPLACE = 'us';

/** The marketplace setting (us, uk or de); the declared default when the value is anything else. */
export async function marketplace(): Promise<string> {
  const value = await host.settings.get('marketplace');
  return typeof value === 'string' && MARKETPLACES.includes(value) ? value : DEFAULT_MARKETPLACE;
}

const QUALITIES = ['standard', 'high'];
const DEFAULT_QUALITY = 'high';

/**
 * The quality setting (standard or high); the declared default when the value is anything else. getDetails reads it
 * only to pick the size it reports. REF-513 owns applying and checking the setting's defaults across requests: it
 * changes this one function.
 */
export async function quality(): Promise<string> {
  const value = await host.settings.get('quality');
  return typeof value === 'string' && QUALITIES.includes(value) ? value : DEFAULT_QUALITY;
}
