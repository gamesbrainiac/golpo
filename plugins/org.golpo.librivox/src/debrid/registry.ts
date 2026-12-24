// The providers this build can use. Tasks 4.5 (TorBox) and 4.6 (Premiumize) add their factories here; until then a
// provider route fails with `network` after the key check, and never falls back to archive.org.
import { premiumizeFactory } from './premiumize.js';
import type { ProviderRegistry } from './provider.js';

export const PROVIDERS: ProviderRegistry = { premiumize: premiumizeFactory };
