// What a debrid provider (TorBox in 4.5, Premiumize in 4.6) must offer, and what the route in `route.ts` does with it.
// The route owns: the key lookup, the stored id, the torrent fetch and its info hash, file matching by name against
// archive.org's sizes, the link host check, the descriptor and the request cap. A provider owns only its own API.
//
// A provider turns its API's answers into the host error codes (design D5) by throwing `host.PluginError`:
//   bad or expired key                       auth-required   "<Label> did not accept the API key"
//   no plan, quota used up, slots full       not-entitled    the reason in plain words
//   429 / rate-limit code                    rate-limited    retryAfterSeconds from Retry-After, 30 when absent
//   5xx, unreadable or wrong-shaped answer   network
//   the host's own transport errors          let them propagate unchanged
// It never puts the key, a link, a request URL or account details in a message or a log entry, never logs a request
// URL or body, never caches, and sends the key only to `apiHost` (the context refuses an Authorization header to any
// other host) through `ctx.fetch`, which counts toward the cap of 8 and is outside `Client`'s response cache.
import type { FetchOptions, FetchResponse, JsonValue } from '@golpoaudio/plugin-sdk/host';

export type ProviderId = 'torbox' | 'premiumize';

/**
 * The label of each route's option in the manifest's `downloadRoute` setting, character for character. The host keeps a
 * `preparing.provider` only when it equals such a label, so this is the one place the words live: the messages and the
 * detail take them from here and test/manifest.test.ts checks them against manifest.json.
 */
export const PROVIDER_LABEL: Readonly<Record<ProviderId, string>> = { torbox: 'TorBox', premiumize: 'Premiumize' };

/** How far a provider is with a transfer that is not ready (design D15): accepted, fetching, or copying to its storage. */
export type PreparingStage = 'queued' | 'fetching' | 'finalising';

/** The only way a provider reaches the network. Same arguments and answers as `host.fetch`. */
export interface ProviderContext {
  fetch(url: string, options?: FetchOptions | null): Promise<FetchResponse<JsonValue>>;
}

/** The torrent the route fetched from archive.org. */
export interface Torrent {
  /** 40 lower-case hex digits. */
  infoHash: string;
  /** The `.torrent` file as standard base64, ready for a `{ base64 }` upload body. */
  base64: string;
}

/**
 * What a provider says about a transfer it holds.
 * - `ready`: every file can be listed and linked now (TorBox `download_present: true`, Premiumize `finished` with a
 *   `folder_id`). TorBox with `download_finished: true` but `download_present: false` is `running`, not `ready`.
 * - `running`: not complete; `percent` is 0 to 100 when the provider says. A queued or copying transfer is `running`.
 *   `stage` is the provider's state mapped by design D15 (absent for a state the table does not name) and `progress`
 *   its own fraction 0..1 when it gives one; neither carries any provider text. `stopped` is true when the provider
 *   has fetched a part and says that nobody shares the rest now (task 7.9; TorBox `stalled`): its `stage` is `queued`
 *   and its `progress`, above 0, is passed on with it.
 * - `failed`: the provider reports an error or a dead transfer.
 * `providerState` is the provider's own state word, for the activity log only (DBR-604; the route filters it).
 * - `missing`: the id is unknown to the provider (the listener deleted it).
 */
export type TransferStatus =
  | { readonly state: 'ready' }
  | { readonly state: 'running'; readonly percent?: number; readonly providerState?: string; readonly stage?: PreparingStage; readonly progress?: number; readonly stopped?: true }
  | { readonly state: 'failed'; readonly percent?: number; readonly providerState?: string }
  | { readonly state: 'missing' };

/** A file of the provider's copy. `name` is the archive's file name, without any leading torrent folder. */
export interface ProviderFile {
  readonly name: string;
  readonly size: number;
}

export interface DebridProvider {
  readonly id: ProviderId;
  /** "TorBox" or "Premiumize": for messages. */
  readonly label: string;
  /** The one host that may receive the key (`api.torbox.app`, `www.premiumize.me`). */
  readonly apiHost: string;

  /**
   * The id of the transfer for this info hash if the account already holds it (any state, even failed), else
   * `undefined`. One list request at most.
   */
  find(ctx: ProviderContext, infoHash: string): Promise<string | undefined>;

  /** Whether the provider's own cache holds the torrent, so that adding it is ready at once. */
  isCached(ctx: ProviderContext, infoHash: string): Promise<boolean>;

  /**
   * Optional, no request: the files of the provider's cached copy as the last `isCached` for this info hash listed
   * them, or `undefined` when that answer listed none. TorBox's cache lists them; the route uses them to refuse a
   * cached copy that is only an archive BEFORE adding anything to the listener's account (DBR-603).
   */
  cachedFiles?(infoHash: string): readonly ProviderFile[] | undefined;

  /**
   * Adds the torrent and returns the id of the new transfer. `cached` is the answer of `isCached`; a provider may then
   * add by info hash (magnet) instead of uploading the file. An add the provider refuses for plan, quota or slots is
   * `not-entitled`. The route stores the returned id; the provider stores nothing.
   */
  add(ctx: ProviderContext, torrent: Torrent, cached: boolean): Promise<string>;

  /** The state of a transfer (see `TransferStatus`). */
  status(ctx: ProviderContext, id: string): Promise<TransferStatus>;

  /** The files of a ready transfer. */
  files(ctx: ProviderContext, id: string): Promise<ProviderFile[]>;

  /**
   * One HTTPS link per requested file, in the order given. For TorBox: `requestdl/batch` with `redirect=false`, never
   * the API permalink. The route checks every link (`checkLink`) before returning it; it may be on any public host.
   */
  links(ctx: ProviderContext, id: string, files: readonly ProviderFile[]): Promise<string[]>;
}

/** Builds a provider around the listener's key. Only the route calls it, and only for the chosen route. */
export type ProviderFactory = (key: string) => DebridProvider;

export type ProviderRegistry = Readonly<Partial<Record<ProviderId, ProviderFactory>>>;
