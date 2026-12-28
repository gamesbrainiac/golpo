// The entry points of the host API and `definePlugin`.
//
// Written by hand from `packages/golpo_plugin_host/doc/host-api-v1.md` section 2 (the capability table is
// the authority; the app's `packages/golpo_core/lib/src/plugins/entry_points.dart` is the code behind
// it). `test/host-types-drift.test.ts` keeps the entry-point names and the capability table equal to the
// document, and `src/plugin/define-plugin.ts` (the run-time half) equal to this file.
//
// How a plugin is written:
//
//     import { definePlugin } from '@golpoaudio/plugin-sdk';
//
//     export default definePlugin(
//       {
//         apiVersion: '1.0',
//         capabilities: ['search', 'account'],
//         permissions: { network: ['api.example.org'], secureStorage: true, signIn: ['login.example.org'] },
//       },
//       {
//         async search(query, page) { ... },
//         async getDetails(id) { ... },
//         async signIn() { ... },
//         ...
//       },
//     );
//
// The first argument repeats what the manifest declares (`golpo-plugin` checks the two are equal, see
// `checkDeclaration`), and the types follow it:
//
//  - the second argument must implement every entry point the declared capabilities require;
//  - an entry point of a capability that is not declared is a compile error naming the capability;
//  - `apiVersion` selects the members of that API minor: a member a later minor added is a compile error
//    naming the member and the minor (the registry is in host.d.ts, `ApiMinorsUpTo`);
//  - the `host` object follows the declaration: `host.fetch` needs `permissions.network`,
//    `host.secureStorage` needs `permissions.secureStorage: true`, `host.auth` needs the `account`
//    capability, whose `permissions.signIn` must then be a non-empty list (and must be absent without it).
//
// A global cannot depend on a function call, so the project states the grants once in a `.d.ts` of its
// own (see host.d.ts) and `definePlugin` checks that statement against the declaration: a mismatch is a
// compile error that says what to add. `golpo-plugin init` writes that file.

import type {
  AccountSummary,
  AcquireResult,
  BookDetails,
  DownloadDescriptor,
  MetadataCandidate,
  ProgressEntry,
  PushProgressResult,
  SearchPage,
  TextDownloadDescriptor,
  TextFormat,
  TextSearchPage,
} from './contracts.js';
import type {
  ApiVersion,
  Host,
  IncludedMembers,
  LaterKeys,
  NotInApiMinor,
  SinceOf,
} from './host.js';

// ---------------------------------------------------------------------------
// Arguments.

/**
 * The query of `search`. Every string is at most 256 characters (`maxGatewayQueryChars`) and must be
 * unchanged by display-text cleaning: no control, format or bidi characters, no line breaks, no leading
 * or trailing spaces. The host sends only the keys the user filled in.
 */
export interface SearchQuery {
  /** The words to search for: the title, or whatever the user typed. */
  readonly text: string;
  /** The author the user filled in. */
  readonly author?: string;
  /** The narrator the user filled in. */
  readonly narrator?: string;
}

/**
 * The page token: `null` for the first page, else the `nextPage` of the previous page (an opaque string
 * of 1 to 512 characters, `pageTokenMaxLength`).
 */
export type PageToken = string | null;

/**
 * The query of `searchTexts` (capability `texts`). `text` and `author` follow the rules of `SearchQuery` (at most 256
 * characters, no control characters); `language`, when the host sends it, is a canonical BCP 47 tag the plugin
 * may use to restrict the results. A bad argument never reaches the plugin: the host answers `invalid-argument`.
 */
export interface TextSearchQuery {
  /** The words to search for. */
  readonly text: string;
  /** The author the user filled in. */
  readonly author?: string;
  /** A canonical BCP 47 tag to restrict the results to. */
  readonly language?: string;
}

/**
 * The query of `lookupMetadata`. `title` is at most 300 characters; `authors` has at most 20 names of at
 * most 200 characters; `isbn` is an ISBN-10 or ISBN-13 with the hyphens and spaces already removed (a
 * final `X` is allowed); `asin` is exactly 10 letters or digits.
 */
export interface MetadataQuery {
  /** The title to match. */
  readonly title: string;
  /** The authors to match. */
  readonly authors: readonly string[];
  /** An ISBN-10 or ISBN-13, digits only. */
  readonly isbn?: string;
  /** An ASIN: exactly 10 letters or digits. */
  readonly asin?: string;
}

/** An item id: opaque, 1 to 256 characters. */
export type ItemId = string;

/** The only acquire method the host sends. Any other value is refused by the host before the plugin is called. */
export type AcquireRequestMethod = 'credit';

/**
 * The third argument of `acquire`, always given. `confirmationToken` records one user confirmation for this
 * plugin, this title and this cost: 22 base64url characters, single-use, good for 60 seconds. Use it as the
 * store's idempotency key (for example an `Idempotency-Key` header) so that a repeat of the same call can
 * never charge twice, and do not charge a call without it.
 */
export type AcquireOptions = { confirmationToken: string };

// ---------------------------------------------------------------------------
// The entry points (section 2). Every one is an exported async function. Any of the five error codes of
// section 5 may be thrown (`throw host.PluginError(code, message)`); the codes a plugin should give are
// named below. A thrown value that is not a `PluginError` is reported as a fault with reason `exception`.

/** Every entry point of the host API and its signature. */
export interface EntryPoints {
  /**
   * `search` (capability `search`): one page of results. Returns a search page; at most 100 valid
   * items are kept (`maxSearchItems`).
   * @param query What to look for.
   * @param page `null` for the first page, else the `nextPage` of the previous page.
   */
  search(query: SearchQuery, page: PageToken): Promise<SearchPage>;

  /**
   * `getDetails` (capability `search`): the details of one title. The `id` in the result must equal the
   * requested `id`, or the whole result is rejected with `id-mismatch`.
   * @param id The id of an item of a search page.
   * @throws `not-entitled` with reason `not-found` when the store no longer lists the id.
   */
  getDetails(id: ItemId): Promise<BookDetails>;

  /**
   * `getDownload` (capability `source`): the download descriptor the host checks before any transfer. The host may
   * itself fail the call with `plugin-fault` reasons `invalid-descriptor` or `unsupported-cipher`.
   * @param id The id of the title to download.
   * @throws `not-entitled` when the user does not own the title.
   */
  getDownload(id: ItemId): Promise<DownloadDescriptor>;

  /**
   * `signIn` (capability `account`): runs the sign-in. The usual body calls `host.auth.openSignIn` with an
   * authorization URL whose redirect address is `host.auth.callbackUrl`, exchanges the returned `code`
   * with `host.fetch`, and keeps the tokens in `host.secureStorage`. Returns nothing or an account
   * summary; the host then reads the account with `getAccount`. The deadline is paused while the sheet waits
   * (at most `pluginUserWaitCapMs` per call).
   * @throws `auth-required` (reason `cancelled` when the user closes the sheet).
   */
  // `void`, not `undefined`: `async signIn() {}` (no return) is the usual body.
  // eslint-disable-next-line @typescript-eslint/no-invalid-void-type
  signIn(): Promise<AccountSummary | void>;

  /**
   * `signOut` (capability `account`): ends the session. The result is ignored. The host wipes the plugin's
   * secure storage afterwards, even when this fails or times out; `host.storage` and settings are kept.
   */
  signOut(): Promise<void>;

  /**
   * `getAccount` (capability `account`): the account summary. The host calls it after a sign-in, on a refresh and
   * before and after every `acquire`, and compares each reported `creditBalance` with what the user confirmed.
   * @throws `auth-required` when the session has expired.
   */
  getAccount(): Promise<AccountSummary>;

  /**
   * `acquire` (capability `account`): obtains the title for the cost the user confirmed. The host calls it
   * only after the user confirms the title and the cost (the item's `availability` credits and the
   * `credit` method of its details). Charge exactly that cost, once. `options.confirmationToken` is the
   * idempotency key (see `AcquireOptions`). The host never cancels a running `acquire`. It opens no sign-in sheet
   * during `acquire`. When the store asks for a new sign-in, throw `auth-required` before you charge: the app offers
   * the sign-in, runs `signIn` and asks the user to confirm again.
   * @param id The id of the title to obtain.
   * @param method How to obtain it.
   * @param options The confirmation token of the user's confirmation.
   * @throws `auth-required` when the session has expired and nothing was charged.
   */
  acquire(id: ItemId, method: AcquireRequestMethod, options: AcquireOptions): Promise<AcquireResult>;

  /**
   * `lookupMetadata` (capability `metadata`): candidate records for a title. At most 10 candidates are kept
   * (`maxMetadataCandidates`; the rest are cut), sorted by `confidence`.
   * @param query The title, authors and identifiers to match.
   */
  lookupMetadata(query: MetadataQuery): Promise<readonly MetadataCandidate[]>;

  /**
   * `pushProgress` (capability `progress-sync`): stores reading positions. The host sends 1 to 1000 entries
   * (`maxProgressEntries`; an empty list is never sent); the book ids are distinct within one call, and only books acquired through
   * this plugin are sent. Returns how many were accepted.
   * @param entries The reading positions to store.
   */
  pushProgress(entries: readonly ProgressEntry[]): Promise<PushProgressResult>;

  /**
   * `pullProgress` (capability `progress-sync`): the entries updated after `since`, or all of them when `since`
   * is `null`.
   * @param since RFC 3339 UTC text (year 1000 to 2999), or `null` for all entries.
   */
  pullProgress(since: string | null): Promise<readonly ProgressEntry[]>;

  /**
   * `searchTexts` (capability `texts`): one page of text results. At most 100 items are kept
   * (`maxTextSearchItems`); `nextPage` is an opaque token of 1 to 512 characters. After a `rate-limited` answer the host does not call it
   * again for `retryAfterSeconds` (60 seconds without a value), and it reports `network` reason `offline` itself
   * when the device is offline. The plugin never writes files. A bad `query` or `page` never reaches the plugin: the host
   * answers `invalid-argument`. The host keeps no paging state and does not stop a plugin that returns the same `nextPage` forever.
   * @param query What to look for.
   * @param page `null` for the first page, else the `nextPage` of the previous page.
   * @throws `auth-required`, `not-entitled`, `rate-limited` or `network`.
   */
  searchTexts(query: TextSearchQuery, page: PageToken): Promise<TextSearchPage>;

  /**
   * `getTextDownload` (capability `texts`): the descriptor of one format of a text. Its `format` must equal the
   * requested one. The descriptor has one `file` and no `contentKey`; the host enforces the allowlist, HTTPS and
   * the 100 MiB size limit (`maxTextDownloadBytes`). It asks again, at most 3 times
   * (`maxTextDescriptorRefreshAttempts`), when the descriptor is about to expire.
   * @param id The id of the text.
   * @param format The format to download.
   * A descriptor the host refuses (wrong `format`, a `contentKey`, a URL off the allowlist) fails the call with `plugin-fault`
   * reason `invalid-descriptor`; the back-off and offline rules of `searchTexts` apply here too, kept apart.
   * @throws `host.PluginError('not-entitled', message, { reason: 'not-found' })` when the text does not offer that format (the format-not-offered error).
   */
  getTextDownload(id: ItemId, format: TextFormat): Promise<TextDownloadDescriptor>;
}

/** The name of an entry point. */
export type EntryPointName = keyof EntryPoints;

// ---------------------------------------------------------------------------
// Capabilities (section 2 table).

/** The entry points each capability requires: exactly the table of host-api-v1.md section 2 and `entry_points.dart`. */
export interface CapabilityEntryPoints {
  readonly search: 'search' | 'getDetails';
  readonly source: 'getDownload';
  readonly account: 'signIn' | 'signOut' | 'getAccount' | 'acquire';
  readonly metadata: 'lookupMetadata';
  readonly 'progress-sync': 'pushProgress' | 'pullProgress';
  readonly texts: 'searchTexts' | 'getTextDownload';
}

/**
 * The optional entry points each capability allows. API 1.0 has none: a capability's entry points are all
 * required and an entry point of an undeclared capability is never called.
 */
export interface CapabilityOptionalEntryPoints {
  readonly search: never;
  readonly source: never;
  readonly account: never;
  readonly metadata: never;
  readonly 'progress-sync': never;
  readonly texts: never;
}

/** A capability value of the manifest. */
export type Capability = keyof CapabilityEntryPoints;

/** The capability that requires the entry point `E`. */
export type CapabilityOf<E extends EntryPointName> = {
  [C in Capability]: E extends CapabilityEntryPoints[C] ? C : never;
}[Capability];

/**
 * The entry points an API minor added, beyond those of the capabilities. A minor adds only optional
 * members, so these are optional too. None in 1.0.
 */
export interface OptionalEntryPointsSince {
  readonly '1.0': Record<never, never>;
}

// ---------------------------------------------------------------------------
// The declaration.

/** The parts of the manifest `definePlugin` needs: what decides the types. `golpo-plugin` checks it equals the manifest. */
export interface PluginDeclaration {
  /** The manifest's `apiVersion`, for example `'1.0'`. */
  readonly apiVersion: ApiVersion;
  /** The manifest's `capabilities`. */
  readonly capabilities: readonly Capability[];
  readonly permissions?: {
    /** The manifest's `permissions.network`: a non-empty list grants `host.fetch`. `"*"` means any public website (API 1.3). */
    readonly network?: readonly string[];
    /** The manifest's `permissions.secureStorage`: `true` grants `host.secureStorage`. */
    readonly secureStorage?: boolean;
    /** The manifest's `permissions.signIn`: required (non-empty) with `account`, absent without it. */
    readonly signIn?: readonly string[];
  };
}

type DeclaredCapabilities<D extends PluginDeclaration> = D['capabilities'][number];

/** The entry points the declared capabilities require. */
export type RequiredEntryPointNames<D extends PluginDeclaration> = CapabilityEntryPoints[DeclaredCapabilities<D>];

/** The type of an entry point whose capability the plugin did not declare. */
export interface RequiresCapability<C extends string> {
  readonly requiresDeclaredCapability: C;
}

type Undeclared<D extends PluginDeclaration> = Exclude<EntryPointName, RequiredEntryPointNames<D>>;

type LaterEntryPoints<D extends PluginDeclaration> = {
  readonly [K in LaterKeys<OptionalEntryPointsSince, D['apiVersion']> & string]?: NotInApiMinor<
    K,
    SinceOf<OptionalEntryPointsSince, K> & string,
    D['apiVersion']
  >;
};

/**
 * The entry points a plugin declaring `D` provides: every entry point its capabilities require, the
 * optional ones of its API minor, and nothing else: an entry point of another capability, or a member a
 * later minor added, has an impossible type that names the capability or the minor.
 */
export type PluginEntries<D extends PluginDeclaration> = Pick<EntryPoints, RequiredEntryPointNames<D>> & {
  readonly [E in Undeclared<D>]?: RequiresCapability<CapabilityOf<E>>;
} & Partial<IncludedMembers<OptionalEntryPointsSince, D['apiVersion']>> &
  LaterEntryPoints<D>;

// ---------------------------------------------------------------------------
// What the declaration grants, and the check against the project's `GolpoHostGrants`.

/** What a declaration grants on `host` (the `GolpoHostGrants` a project states must say the same). */
export interface DeclaredGrants<D extends PluginDeclaration> {
  readonly apiVersion: D['apiVersion'];
  readonly network: D['permissions'] extends { readonly network: readonly [string, ...string[]] } ? true : false;
  readonly secureStorage: D['permissions'] extends { readonly secureStorage: true } ? true : false;
  readonly account: 'account' extends DeclaredCapabilities<D> ? true : false;
}

/** The `host` object of a plugin that declares `D`. */
export type HostFor<D extends PluginDeclaration> = Host<DeclaredGrants<D>>;

type StatedGrant<K extends 'network' | 'secureStorage' | 'account'> = GolpoHostGrants extends { readonly [P in K]: true }
  ? true
  : false;

type StatedVersion = GolpoHostGrants extends { readonly apiVersion: infer V } ? V : undefined;

type SignInProblem<D extends PluginDeclaration> = 'account' extends DeclaredCapabilities<D>
  ? D['permissions'] extends { readonly signIn: readonly [string, ...string[]] }
    ? never
    : 'the account capability needs permissions.signIn: a non-empty list of sign-in hosts'
  : D['permissions'] extends { readonly signIn: readonly string[] }
    ? 'permissions.signIn needs the account capability'
    : never;

type GrantProblem<D extends PluginDeclaration, K extends 'network' | 'secureStorage' | 'account'> = [
  DeclaredGrants<D>[K],
] extends [StatedGrant<K>]
  ? never
  : `GolpoHostGrants must say ${K}: ${DeclaredGrants<D>[K]} to match the declaration (declare global { interface GolpoHostGrants { ... } })`;

type VersionProblem<D extends PluginDeclaration> = [StatedVersion] extends [D['apiVersion']]
  ? never
  : `GolpoHostGrants must say apiVersion: '${D['apiVersion']}' to match the declaration (declare global { interface GolpoHostGrants { ... } })`;

/** What is wrong between the declaration and the project's stated grants; `never` when nothing is. */
export type DeclarationProblems<D extends PluginDeclaration> =
  | SignInProblem<D>
  | GrantProblem<D, 'network'>
  | GrantProblem<D, 'secureStorage'>
  | GrantProblem<D, 'account'>
  | VersionProblem<D>;

/** `unknown` when the declaration is consistent, else an object type that carries the problem text. */
export type DeclarationCheck<D extends PluginDeclaration> = [DeclarationProblems<D>] extends [never]
  ? unknown
  : { readonly declarationProblem: DeclarationProblems<D> };

/**
 * Declares the plugin and returns its entry points, typed as described at the top of this file. At run
 * time it checks the declaration and that every required entry point is a function (a `TypeError` while
 * the bundle loads otherwise), and returns `entries` itself: `export default definePlugin(...)` is what
 * `golpo-plugin build` turns into the global entry points the app's sandbox calls. It needs no Node.js
 * API and is part of the plugin bundle.
 */
export function definePlugin<const D extends PluginDeclaration>(
  declaration: D & DeclarationCheck<D>,
  entries: PluginEntries<D>,
): PluginEntries<D>;
