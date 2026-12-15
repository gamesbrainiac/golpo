// The user's settings of the mock store plugin, read live from host.settings. Entry points read only what they need.
// Read live on every call (nothing is cached at module level), so a changed setting applies to the next call. A stored
// value that is not one of the declared options is never sent: the declared default (equal to manifest.json) applies.
//
// Requests that carry the marketplace: GET /v1/titles?marketplace= (search), GET /v1/titles/<id>?marketplace=
// (getDetails and getDownload) and the marketplace field of the POST /v1/purchases body (acquire; left out for the
// store's default us). Requests that carry the quality: GET /v1/titles/<id>/licence?quality= (getDownload); getDetails
// reads it only to pick the size it reports. No other request carries either setting.
// Spend confirmation and Wi-Fi-only downloads are host concerns: no setting exists for them (see README).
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
 * only to pick the size it reports.
 */
export async function quality(): Promise<string> {
  const value = await host.settings.get('quality');
  return typeof value === 'string' && QUALITIES.includes(value) ? value : DEFAULT_QUALITY;
}
