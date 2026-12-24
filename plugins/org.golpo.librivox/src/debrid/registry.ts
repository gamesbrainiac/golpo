// The providers this build can use. A chosen provider with no factory here fails with `network` after the key check;
// a provider route never falls back to archive.org.
import { premiumizeFactory } from './premiumize.js';
import type { ProviderRegistry } from './provider.js';
import { torboxFactory } from './torbox.js';

export const PROVIDERS: ProviderRegistry = { torbox: torboxFactory, premiumize: premiumizeFactory };
