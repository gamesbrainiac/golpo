// The provider route of `getDownload` (design D2 to D8). One call does one step and returns: it may add the archive's
// torrent at the provider and then ask the host to come back (`rate-limited`, 30 seconds), or, when the provider's copy
// is ready, return the links of the files the direct route would have chosen.
//
// Rules kept here, whatever the provider:
// - Provider requests never go through `Client`'s cache (that cache keys by URL in `host.storage`, and a TorBox link
//   or answer carries the key). Every request of the provider flow (the torrent fetch and each provider API request)
//   goes through `Budget`, which allows 8 per call. The feed and archive metadata requests are `Client`'s own, capped
//   at 3 and not counted here.
// - No fallback: nothing in this file ever returns an archive.org file URL.
// - The key is held by the provider object only. A message of a thrown error is checked for the key before it leaves.
// - Sizes are archive.org's, never the provider's; a provider copy that lacks a file or disagrees on size is an error.
import type { FetchOptions, FetchResponse, JsonValue, PreparingDetail } from '@golpoaudio/plugin-sdk/host';
import { retryAfterSeconds } from '../client.js';
import { fetchListed, usableHost } from '../hosts.js';
import { logFailure, offerOf, shortName, wholePercent, cleanWord } from './diagnostics.js';
import { containsKey } from './key-forms.js';
import { type DebridProvider, type ProviderContext, type ProviderFile, PROVIDER_LABEL, type TransferStatus } from './provider.js';
import { base64ToBytes, infoHashOf } from './torrent.js';

export const MAX_PROVIDER_REQUESTS = 8;
export const NOT_READY_RETRY_SECONDS = 30;
export const LINK_LIFETIME_MS = 50 * 60 * 1000;
export const STALL_MS = 10 * 60 * 1000;

/** A file the direct route chose: its name and size come from archive.org's metadata. */
export interface ChosenFile {
  name: string;
  size: number;
}

interface Stored {
  id: string;
  at: number;
  /**
   * Tasks 7.7 to 7.9: when (ms) the provider last showed a sign that the fetch is under way, stopped part way or over: a
   * figure above 0 that the row shows, or a message about copying the files. From then on an answer without a fetch figure means the fetch is over
   * ("Almost ready") for `FINALISING_LIMIT_MS`. Kept with the transfer id in the plugin's storage, so it survives a restart
   * of the app and goes with the record. Absent until a sign was seen. A record of the first 0.2.6 builds holds
   * `reached: true`: read as a sign seen now.
   */
  reached?: number;
}

const isRecord = (value: unknown): value is Record<string, unknown> => typeof value === 'object' && value !== null && !Array.isArray(value);

/** Counts and forwards the requests of one provider flow; refuses the 9th. */
class Budget implements ProviderContext {
  private sent = 0;
  /** The HTTP status of the last answer, for the log line of a message that carried the key. */
  lastStatus: number | undefined;

  constructor(
    private readonly provider: DebridProvider['id'],
    private readonly apiHost: string,
    private readonly key: string,
  ) {}

  async fetch(url: string, options?: FetchOptions | null): Promise<FetchResponse<JsonValue>> {
    if (this.sent >= MAX_PROVIDER_REQUESTS) {
      logFailure(this.provider, 'the request cap of one call was reached', { requests: this.sent });
      throw new host.PluginError('network', `more than ${MAX_PROVIDER_REQUESTS} provider requests would be needed for one call`);
    }
    const target = usableHost(url, 'own-request');
    const headers = options?.headers ?? {};
    const authorised = Object.keys(headers).some((name) => name.toLowerCase() === 'authorization');
    const raw = options?.body;
    const body = typeof raw === 'string' ? raw : (raw?.base64 ?? '');
    const carries = [url, body, ...Object.values(headers)].some((text) => containsKey(String(text), this.key));
    if (target === undefined || ((authorised || carries) && target !== this.apiHost)) {
      throw new host.PluginError('network', 'a request that carries the key may only go to the provider');
    }
    this.sent += 1;
    const answer = (await fetchListed(url, options ?? {})) as FetchResponse<JsonValue>;
    this.lastStatus = answer.status;
    return answer;
  }
}

const storageKey = (provider: DebridProvider, identifier: string): string => `debrid.${provider.id}.${identifier}`;

async function readStored(provider: DebridProvider, identifier: string): Promise<Stored | undefined> {
  const value = await host.storage.get(storageKey(provider, identifier));
  if (!isRecord(value) || typeof value['id'] !== 'string' || value['id'] === '' || typeof value['at'] !== 'number') return undefined;
  const reached = value['reached'];
  const seen = typeof reached === 'number' && Number.isFinite(reached) ? reached : reached === true ? Date.now() : undefined;
  return { id: value['id'], at: value['at'], ...(seen === undefined ? {} : { reached: seen }) };
}

/**
 * How long after its last sign (a fetch figure above 0, or copying) a transfer may stay "almost ready" on answers
 * without a figure: the design's own limit for one preparation, `downloadPrepareCap` of the app (30 minutes). Past it the
 * plugin gives the transfer up like a stalled one (task 7.8), so a dead transfer is not hidden behind "Almost ready".
 */
export const FINALISING_LIMIT_MS = 30 * 60 * 1000;
/** The sign is written to storage at most this often (a poll every 30 seconds would otherwise write every time). */
const SIGN_WRITE_EVERY_MS = 60 * 1000;

async function fetchTorrent(provider: DebridProvider, budget: Budget, identifier: string): Promise<{ infoHash: string; base64: string }> {
  const url = `https://archive.org/download/${identifier}/${identifier}_archive.torrent`;
  // Through the budget but with no headers: archive.org never sees the key.
  const res = (await budget.fetch(url, { responseType: 'bytes' })) as FetchResponse<string>;
  if (res.status !== 200) logFailure(provider.id, 'archive.org did not give the torrent', { status: res.status });
  if (res.status === 429 || res.status === 503) {
    throw new host.PluginError('rate-limited', `the archive answered ${res.status}`, { retryAfterSeconds: retryAfterSeconds(res.headers['retry-after'], Date.now()) });
  }
  if (res.status === 404) throw new host.PluginError('not-entitled', 'the archive has no torrent for this item');
  if (res.status !== 200 || typeof res.body !== 'string') throw new host.PluginError('network', `the archive answered ${res.status} for the torrent`);
  const bytes = base64ToBytes(res.body);
  const infoHash = bytes === undefined ? undefined : infoHashOf(bytes);
  if (infoHash === undefined) {
    logFailure(provider.id, 'the archive torrent is not readable', { status: res.status });
    throw new host.PluginError('network', 'the archive torrent is not readable');
  }
  return { infoHash, base64: res.body };
}

/**
 * True when the answer is a sign that the fetch is under way or over: a figure above 0 while fetching, a fetch stopped
 * part way, or copying. A stopped fetch counts (task 7.9) because it can go on when somebody shares the rest: the plugin
 * does not give it up, the row says that it is stopped, and the app's own 30 minutes end the wait.
 */
function isSign(status: Extract<TransferStatus, { state: 'running' }>): boolean {
  if (status.stage === 'finalising' || status.stopped === true) return true;
  return status.stage === 'fetching' && status.progress !== undefined && status.progress > 0;
}

/**
 * The detail of a still-preparing answer (design D15): the route's own label, the stage, and the provider's fraction
 * only while the stage is `fetching` (task 7.6: no figure until it is about fetching the files) or the fetch is stopped
 * part way (task 7.9: `queued` with a figure, which the app words as "Stopped at 93%"). Once a sign was seen
 * (`seen`, tasks 7.7 and 7.8), an answer without a fetch figure says `finalising`, whatever the provider's state word
 * is, except the provider's own `queued`: the row then reads "Almost ready" and never "Waiting for it to prepare the
 * files". A figure, even 0, is shown as it is. Nothing else leaves this function.
 */
function preparingDetail(provider: DebridProvider, status: Extract<TransferStatus, { state: 'running' }>, seen: boolean): PreparingDetail {
  const { progress } = status;
  const shown = progress !== undefined && (status.stage === 'fetching' || status.stopped === true);
  const stage = seen && !shown && status.stage !== 'queued' ? 'finalising' : status.stage;
  return { provider: PROVIDER_LABEL[provider.id], ...(stage === undefined ? {} : { stage }), ...(shown ? { progress } : {}) };
}

/** The `not-ready` error: the host asks again after 30 seconds. */
const preparing = (provider: DebridProvider, status: Extract<TransferStatus, { state: 'running' }>, reached: boolean): Error =>
  new host.PluginError('rate-limited', `Preparing at ${provider.label}${status.percent === undefined ? '' : `: ${Math.round(status.percent)}%`}`, {
    retryAfterSeconds: NOT_READY_RETRY_SECONDS,
    preparing: preparingDetail(provider, status, reached),
  });

const matches = (files: readonly ProviderFile[], name: string): ProviderFile | undefined => files.find((f) => f.name === name);

const ARCHIVE_NAME = /\.(zip|rar|7z|tar|tgz|tar\.gz)$/i;

/**
 * Refuses a provider copy that holds none of the chosen chapter files (DBR-603). TorBox stores a torrent of 100 files
 * or more as one zip when it is allowed to (`allow_zip`, default true), and a copy already in TorBox's shared cache
 * keeps the form it was cached in, whatever `allow_zip=false` the plugin sends (live check of 2026-12-24 on
 * `pride_and_prejudice_librivox`). Removing the item from the listener's account does not help then, so the reason
 * names the other route only. The same reason is written to the activity log. File names are archive.org's public
 * names; no key, link or id is in either.
 */
function refuseArchiveOnly(provider: DebridProvider, chosen: readonly ChosenFile[], listed: readonly ProviderFile[]): void {
  if (chosen.length === 0 || chosen.some((file) => matches(listed, file.name) !== undefined)) return;
  const archive = listed.find((f) => ARCHIVE_NAME.test(f.name));
  const reason =
    archive === undefined
      ? `${provider.label}'s copy has none of this recording's chapter files, so its chapters cannot be downloaded separately; use the LibriVox (archive.org) route for this book`
      : `${provider.label} offers this recording only as one archive file (${archive.name}), so its chapters cannot be downloaded separately; use the LibriVox (archive.org) route for this book`;
  host.log.warn(reason, { provider: provider.id, files: listed.length, ...offerOf(listed), chosen: chosen.length });
  throw new host.PluginError('not-entitled', reason);
}

/**
 * One link that the provider's API has just handed out: `https`, port 443, no user part, any public host (the providers
 * serve files from servers nobody can list). Never the provider's API itself, and never the key where the provider does not
 * put it: only a TorBox link carries it, and it goes to the host that this link names and to no other (the app keeps such
 * a link in its own domain on a redirect). No part of the link is logged or put in a message.
 */
function checkLink(provider: DebridProvider, key: string, link: string): void {
  const linkHost = usableHost(link, 'handed-out-link');
  if (linkHost === undefined) {
    logFailure(provider.id, 'a download link has an address the plugin does not use');
    throw new host.PluginError('network', `${provider.label} returned a link that is not usable`);
  }
  if (linkHost === provider.apiHost) throw new host.PluginError('network', `${provider.label} returned an API link, not a download link`);
  if (provider.id !== 'torbox' && containsKey(link, key)) throw new host.PluginError('network', `${provider.label} returned a link that carries the key`);
}

async function run(provider: DebridProvider, key: string, identifier: string, chosen: readonly ChosenFile[], budget: Budget): Promise<string[]> {
  const ctx: ProviderContext = budget;
  const now = Date.now();
  let stored = await readStored(provider, identifier);
  let repeated = false;
  for (;;) {
    if (stored === undefined) {
      const torrent = await fetchTorrent(provider, budget, identifier);
      let id = await provider.find(ctx, torrent.infoHash);
      if (id === undefined) {
        const cached = await provider.isCached(ctx, torrent.infoHash);
        const cachedFiles = cached ? provider.cachedFiles?.(torrent.infoHash) : undefined;
        if (cachedFiles !== undefined) refuseArchiveOnly(provider, chosen, cachedFiles);
        id = await provider.add(ctx, torrent, cached);
      }
      stored = { id, at: now };
      await host.storage.set(storageKey(provider, identifier), { id, at: now });
    }
    const status = await provider.status(ctx, stored.id);
    if (status.state === 'missing' && !repeated) {
      // The listener deleted it at the provider: forget it and add again, once.
      await host.storage.remove(storageKey(provider, identifier));
      stored = undefined;
      repeated = true;
      continue;
    }
    if (status.state === 'missing' || status.state === 'failed') {
      logFailure(provider.id, `${provider.label} could not fetch this recording`, {
        state: status.state,
        providerState: status.state === 'failed' ? cleanWord(status.providerState) : undefined,
        percent: status.state === 'failed' ? wholePercent(status.percent) : undefined,
      });
      await host.storage.remove(storageKey(provider, identifier));
      throw new host.PluginError('network', `${provider.label} could not fetch this recording`);
    }
    if (status.state === 'running') {
      // A transfer that showed a sign has started. Its "almost ready" lasts `FINALISING_LIMIT_MS` from the last sign.
      let seenAt = stored.reached;
      if (isSign(status)) {
        if (seenAt === undefined || now - seenAt >= SIGN_WRITE_EVERY_MS) {
          stored = { ...stored, reached: now };
          try {
            await host.storage.set(storageKey(provider, identifier), stored as unknown as JsonValue);
          } catch (error) {
            // Not remembering only means a later answer without a figure may say "waiting" again; say so in the log.
            host.log.warn('the fetch state of a provider transfer could not be kept', { provider: provider.id, error: String(error) });
          }
        }
        seenAt = now;
      }
      if (seenAt !== undefined && now - seenAt > FINALISING_LIMIT_MS) {
        logFailure(provider.id, `${provider.label} did not finish this recording in time`, {
          state: 'stalled',
          providerState: cleanWord(status.providerState),
          percent: wholePercent(status.percent),
          waitedMinutes: Math.floor((now - seenAt) / 60000),
        });
        await host.storage.remove(storageKey(provider, identifier));
        throw new host.PluginError('network', `${provider.label} could not fetch this recording`);
      }
      const reached = seenAt !== undefined;
      if (!reached && (status.percent ?? 0) <= 0 && now - stored.at > STALL_MS) {
        logFailure(provider.id, `${provider.label} did not start this recording in time`, {
          state: 'stalled',
          providerState: cleanWord(status.providerState),
          percent: wholePercent(status.percent),
          waitedMinutes: Math.floor((now - stored.at) / 60000),
        });
        await host.storage.remove(storageKey(provider, identifier));
        throw new host.PluginError('network', `${provider.label} could not fetch this recording`);
      }
      throw preparing(provider, status, reached);
    }
    break;
  }

  const id = stored.id;
  const listed = await provider.files(ctx, id);
  refuseArchiveOnly(provider, chosen, listed);
  const picked: ProviderFile[] = [];
  for (const file of chosen) {
    const found = matches(listed, file.name);
    if (found === undefined) {
      logFailure(provider.id, `${provider.label}'s copy lacks a chosen file`, { ...offerOf(listed), chosen: chosen.length, missing: shortName(file.name) });
      throw new host.PluginError('not-entitled', `${provider.label}'s copy lacks the file ${file.name}`);
    }
    if (found.size !== file.size) {
      logFailure(provider.id, `${provider.label}'s copy differs in size from archive.org`, { file: shortName(file.name), expectedBytes: file.size, actualBytes: found.size });
      throw new host.PluginError('network', `${provider.label}'s copy does not match archive.org`);
    }
    picked.push(found);
  }
  const links = await provider.links(ctx, id, picked);
  if (links.length !== picked.length) throw new host.PluginError('network', `${provider.label} returned the wrong number of links`);
  for (const link of links) checkLink(provider, key, link);
  return links;
}

/** The provider links of `chosen`, in order, or a thrown `PluginError`. The key never leaves in a message. */
export async function providerLinks(provider: DebridProvider, key: string, identifier: string, chosen: readonly ChosenFile[]): Promise<string[]> {
  const budget = new Budget(provider.id, provider.apiHost, key);
  try {
    return await run(provider, key, identifier, chosen, budget);
  } catch (error) {
    if (error instanceof Error && key !== '' && containsKey(error.message, key)) {
      logFailure(provider.id, 'a provider failure message carried the key and was replaced', { status: budget.lastStatus });
      throw new host.PluginError('network', `${provider.label} request failed`);
    }
    throw error;
  }
}
