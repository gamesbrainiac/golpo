---
title: Combined capabilities guide
targets: "1.2"
---

# Combined capabilities guide

This guide shows you how to write a store-style [plugin](glossary.md#plugin): one plugin that declares the `search`, `account` and `source` [capabilities](glossary.md#capability) together. The three capability guides explain each part alone. This guide follows one title from the search result to the downloaded file, and shows how the parts share a sign-in.

The guide targets [host API](glossary.md#host-api) 1.2. Its worked example is the mock store plugin. The code on this page is the plugin's real source, from `plugins/org.golpo.mockstore/` in the [Golpo repository](https://github.com/gamesbrainiac/golpo). Read [search.md](search.md), [account.md](account.md) and [source.md](source.md) first. They hold the field tables that this guide does not repeat. For every field and limit, see [entry-points.md](../reference/entry-points.md), [errors.md](../reference/errors.md) and [limits.md](../reference/limits.md).

## When to use all three

A store sells or lends audiobooks to a signed-in user. The user finds a title, gets it with [credits](glossary.md#credit) and downloads the files. One capability covers each step:

| Step | Capability | [Entry points](glossary.md#entry-point) |
| --- | --- | --- |
| Find a title and see what it costs this user | `search` | `search`, `getDetails` |
| Sign in, read the balance, obtain a title | `account` | `signIn`, `signOut`, `getAccount`, `acquire` |
| Hand the host the files of an owned title | `source` | `getDownload` |

Declare all three when your store has an account. A plugin with `search` and `source` only cannot offer a title that the user must obtain first. A plugin with `account` alone has nothing to obtain. The host calls the [entry points](glossary.md#entry-point) one at a time in one shared [sandbox](glossary.md#sandbox). So the three capabilities share one set of tokens in `host.secureStorage`.

### The mock store plugin is a test plugin

**Development only.** The mock store plugin talks to a test store that runs on a developer's own machine, from `tools/mock-store/` in the repository. No real store stands behind it. Release builds of the app never include it. The host name `mock-store.golpo.test` does not exist on the internet. Do not use that name, the client id or the callback address in your plugin. This guide uses the plugin because every request it makes has a recorded answer. You can follow the whole flow with no store and no network.

### What the app does today

The app calls all seven entry points. Search shows the titles, and the book screen shows the details. The host shows the sign-in sheet and the spending confirmation, watches the balance and downloads the files.

## The manifest of a store-style plugin

The [manifest](glossary.md#manifest) of the mock store plugin is:

<!-- include: ../../../plugins/org.golpo.mockstore/manifest.json -->

Four fields carry the combination:

- `capabilities` lists `account`, `search` and `source`. The plugin must export every entry point of every capability it lists.
- `permissions.network` lists the host of the store's API and its files. The host refuses a request, and a file address, on any other host. Add a host for a separate content server.
- `permissions.signIn` lists the exact hosts where the user types the password. It must be present with `account` and absent without it. The host refuses a wildcard. Every sign-in host must also be in `permissions.network`.
- `permissions.secureStorage` is `true`, so the plugin can keep tokens.

The `settings` of the mock store plugin change only what the plugin asks for. They pick the marketplace of the catalogue and the audio quality of the licence. The plugin reads both on each call. A change applies to the next call. It has no setting for the spending confirmation, because the host always shows that sheet.

`src/golpo-grants.d.ts` repeats the grants, as `golpo-plugin init` writes it. `definePlugin` checks the two against each other. Here is the entry file. It declares the three capabilities again and exports the seven entry points:

<!-- include: ../../../plugins/org.golpo.mockstore/src/index.ts typecheck manifest=../../../plugins/org.golpo.mockstore/manifest.json -->

## The flow end to end

Read the plugin in the order a user meets it. Each part below names its source file and shows it.

### Sign in through the host

`signIn` runs the authorization code flow with PKCE. The plugin draws a `state` value and a verifier with `host.crypto`. It opens the host's sign-in sheet with `host.auth.openSignIn` on the store's page. The sheet is a web view that the host owns, so the plugin never sees the password. When the store redirects to the callback address, the host closes the sheet and hands the plugin the final address. The plugin checks `state`, takes the `code` and exchanges it for tokens with `host.fetch`. [account.md](account.md) explains each step. This is the whole file:

<!-- include: ../../../plugins/org.golpo.mockstore/src/signin.ts typecheck manifest=../../../plugins/org.golpo.mockstore/manifest.json -->

The sheet cannot run without the host. So the walkthrough below starts at the callback address, which is the value that `openSignIn` returns. It runs the code exchange against the recorded answer and then reads the account. The sample calls `finishSignIn` with the callback address of a finished sign-in. It returns the account that the store sends for the new session:

```ts run network=mock-store.golpo.test secureStorage=true entry=finishSignIn fixtures=../../../plugins/org.golpo.mockstore/fixtures
const STORE = 'https://mock-store.golpo.test';

const form = (fields: Record<string, string>): string =>
  Object.entries(fields)
    .map(([key, value]) => `${encodeURIComponent(key)}=${encodeURIComponent(value)}`)
    .join('&');

export async function finishSignIn(callbackUrl: string): Promise<unknown> {
  const code = /[?&]code=([^&]+)/.exec(callbackUrl)?.[1];
  if (code === undefined) throw host.PluginError('auth-required', 'The store sent no code');
  const exchange = await host.fetch(`${STORE}/oauth/token`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: form({
      grant_type: 'authorization_code',
      code,
      code_verifier: 'a-verifier-the-sample-made-up',
      redirect_uri: 'golpo-plugin://callback/org.golpo.mockstore',
      client_id: 'org.golpo.mockstore',
    }),
    responseType: 'json',
  });
  const tokens = exchange.body as { access_token: string; refresh_token: string };
  await host.secureStorage.set('refresh_token', tokens.refresh_token);
  await host.secureStorage.set('access_token', tokens.access_token);
  const account = await host.fetch(`${STORE}/v1/account`, {
    headers: { authorization: `Bearer ${tokens.access_token}` },
    responseType: 'json',
  });
  return account.body;
}
```

```json input
["golpo-plugin://callback/org.golpo.mockstore?code=code-signin&state=any"]
```

```json output
{ "displayName": "Reader Seed", "credits": 3, "ownedCount": 0 }
```

### Tokens and refresh across entry points

All three capabilities use the one token manager in `src/tokens.ts`. Every authenticated request of every entry point goes through its `authorisedFetch`. The manager reads the tokens from secure storage, refreshes an access token that is about to end, and resends a request once after a 401. It keeps one refresh in flight, so `search` and `getDetails` that run together send one refresh request. It stores the rotated refresh token before it uses the new access token. A refresh that the store rejects ends the session: the manager removes the tokens and the next call fails with `auth-required`. Here is the file:

<!-- include: ../../../plugins/org.golpo.mockstore/src/tokens.ts typecheck manifest=../../../plugins/org.golpo.mockstore/manifest.json -->

The entry points `search`, `getAccount`, `acquire` and `getDownload` share the manager. A session that expires in one of them is repaired for all. The sample below shows one repair. It starts with an access token that the store no longer accepts. The first request gets a 401. The sample refreshes, stores the rotated refresh token and sends the same request again. It returns the account and the refresh token it now holds:

```ts run network=mock-store.golpo.test secureStorage=true entry=readAccountAfterExpiry fixtures=../../../plugins/org.golpo.mockstore/fixtures
const STORE = 'https://mock-store.golpo.test';

export async function readAccountAfterExpiry(): Promise<unknown> {
  await host.secureStorage.set('refresh_token', 'refresh-refresh-ok');
  await host.secureStorage.set('access_token', 'access-refresh-ok');

  let access = (await host.secureStorage.get('access_token')) ?? '';
  let answer = await host.fetch(`${STORE}/v1/account`, { headers: { authorization: `Bearer ${access}` }, responseType: 'json' });
  if (answer.status === 401) {
    const refresh = (await host.secureStorage.get('refresh_token')) ?? '';
    const renewed = await host.fetch(`${STORE}/oauth/token`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(refresh)}&client_id=org.golpo.mockstore`,
      responseType: 'json',
    });
    const tokens = renewed.body as { access_token: string; refresh_token: string };
    await host.secureStorage.set('refresh_token', tokens.refresh_token);
    await host.secureStorage.set('access_token', tokens.access_token);
    access = tokens.access_token;
    answer = await host.fetch(`${STORE}/v1/account`, { headers: { authorization: `Bearer ${access}` }, responseType: 'json' });
  }
  return { account: answer.body, refreshToken: await host.secureStorage.get('refresh_token') };
}
```

```json output
{
  "account": { "displayName": "Reader Seed", "credits": 3, "ownedCount": 0 },
  "refreshToken": "refresh-refresh-ok-2"
}
```

### Search with availability

`search` reads the store's public catalogue, so a signed-out user can search. The plugin adds what this account sees. A title in the account's library is `'owned'`. A title that the store sells for a credit is `{ credits: 1 }`. A title that is neither is not available to this user, so the plugin leaves it out. `getDetails` applies the same rule. It also reports `acquireMethods`. That list holds `credit` only when the title can be obtained and the balance is at least one credit. Here is the search:

<!-- include: ../../../plugins/org.golpo.mockstore/src/search.ts typecheck manifest=../../../plugins/org.golpo.mockstore/manifest.json -->

The sample searches for `dracula` with no account. It maps the store's answer to the item shape and sets the availability from the store's `creditEligible` flag. The store has no price, and the sample reports none:

```ts run network=mock-store.golpo.test entry=search fixtures=../../../plugins/org.golpo.mockstore/fixtures
import type { SearchPage, SearchQuery } from '@golpoaudio/plugin-sdk';

interface StoreTitle {
  id: string;
  title: string;
  authors: string[];
  creditEligible: boolean;
}

export async function search(query: SearchQuery): Promise<SearchPage> {
  const answer = await host.fetch(`https://mock-store.golpo.test/v1/titles?marketplace=us&q=${encodeURIComponent(query.text)}`, {
    responseType: 'json',
  });
  const titles = (answer.body as unknown as { items: StoreTitle[] }).items;
  return {
    items: titles
      .filter((t) => t.creditEligible)
      .map((t) => ({ id: t.id, title: t.title, authors: t.authors, availability: { credits: 1 } })),
  };
}
```

```json input
[{ "text": "dracula" }, null]
```

```json output
{
  "items": [
    { "id": "dracula", "title": "Dracula", "authors": ["Bram Stoker"], "availability": { "credits": 1 } }
  ]
}
```

### What the host will not accept

The store decides what a title costs. The host decides what a plugin may say about it. These rules protect the user from a charge they did not see:

- **No money prices.** `availability` is `'free'`, `'owned'` or `{ credits: n }` with `n` from 1 to 1000. An item with a `price` key is dropped. Golpo supports no purchase with money anywhere in the plugin API.
- **No purchase links.** A plugin cannot send the user to a store page to pay. A `coverUrl`, a `sampleUrl` and a file address are the only addresses of a result, and the host checks each against `permissions.network`.
- **No ownership from search results.** `'owned'` must come from the store's record of the account, as the plugin reads it from the library. Never mark a title `'owned'` because the search answer says so, because it was `free` before or because the plugin cached it. The host trusts the claim, and a wrong claim sends the user to a download that fails.
- **No other spend.** Do not buy, renew or top up through `host.fetch` in any entry point. The host cannot see inside such a request. [security.md](security.md) explains this risk.

### Acquire with the host's confirmation

The user taps a title that costs credits. The host reads the details, shows its own confirmation sheet with the title, the plugin name and the exact credits, and waits for a tap. No setting skips the sheet. Only then does it call `acquire(id, 'credit', { confirmationToken })`. The token is single-use, expires after 60 seconds and belongs to one title of one plugin.

The plugin uses the token as the store's idempotency key. A resend of the same request, such as the one after a 401, then cannot charge twice. Before the request, the plugin asks the store whether the account already owns the title. So a retry after a lost answer finds the title owned and charges nothing. Around the call the host reads the balance twice and suspends a plugin whose balance drops without a confirmed spend. This is the file:

<!-- include: ../../../plugins/org.golpo.mockstore/src/acquire.ts typecheck manifest=../../../plugins/org.golpo.mockstore/manifest.json -->

The sample runs the purchase against the recorded answers. It checks ownership, sends one purchase with the token as the idempotency key and returns `owned`:

```ts run network=mock-store.golpo.test secureStorage=true entry=acquire fixtures=../../../plugins/org.golpo.mockstore/fixtures
export async function acquire(id: string, method: string, options: { confirmationToken: string }): Promise<{ status: string }> {
  if (method !== 'credit') throw host.PluginError('not-entitled', 'Only credits are supported');
  await host.secureStorage.set('access_token', 'access-buy');
  const headers = { authorization: 'Bearer access-buy' };

  const owned = await host.fetch(`https://mock-store.golpo.test/v1/library/${encodeURIComponent(id)}`, { headers, responseType: 'json' });
  if (owned.status === 200) return { status: 'owned' };

  const purchase = await host.fetch('https://mock-store.golpo.test/v1/purchases', {
    method: 'POST',
    headers: { ...headers, 'content-type': 'application/json', 'idempotency-key': options.confirmationToken },
    body: JSON.stringify({ titleId: id, method: 'credit' }),
    responseType: 'json',
  });
  return { status: purchase.status === 201 ? 'owned' : 'pending' };
}
```

```json input
["moby-dick", "credit", { "confirmationToken": "T1AAAAAAAAAAAAAAAAAAAA" }]
```

```json output
{ "status": "owned" }
```

### Download descriptors

After the title is owned, the host calls `getDownload(id)`. The plugin asks the store for a current licence and maps it to a [descriptor](glossary.md#descriptor). The plugin never downloads or decrypts a file. These rules from [source.md](source.md) apply to a store:

- Every file address is HTTPS and on a host of `permissions.network`. The licence of the mock store gives paths on the store's own host, and the plugin makes them absolute.
- Every file has `sizeBytes`. A file with no size makes the plugin throw `not-entitled`, because the host rejects the descriptor.
- `sha256` is the digest of the file as the store sends it, in lower-case hex. For an encrypted file that means the encrypted bytes.
- A [content key](glossary.md#content-key) names the scheme, the key and the IVs. [source.md](source.md) lists the schemes and explains which one to choose. The mock store uses `aes-256-ctr` with one IV for each file, and the plugin copies the key into the descriptor and nowhere else.
- `expiresAt` is when the first signed address stops working. The host asks for a fresh descriptor when it is within 60 seconds. So every call asks the store again and caches nothing. Only the signed addresses change between calls. The key and IVs belong to the purchase.

The plugin keeps the key out of logs and error messages. Here is the file:

<!-- include: ../../../plugins/org.golpo.mockstore/src/download.ts typecheck manifest=../../../plugins/org.golpo.mockstore/manifest.json -->

The sample reads a recorded licence and states what the descriptor holds. It shows the count of files, the first file's size and digest, the scheme and the expiry:

```ts run network=mock-store.golpo.test secureStorage=true entry=describeDownload fixtures=../../../plugins/org.golpo.mockstore/fixtures
interface LicenceFile {
  url: string;
  sizeBytes: number;
  sha256: string;
}

export async function describeDownload(id: string): Promise<unknown> {
  const answer = await host.fetch(`https://mock-store.golpo.test/v1/titles/${encodeURIComponent(id)}/licence?quality=high`, {
    headers: { authorization: 'Bearer access-download' },
    responseType: 'json',
  });
  const licence = answer.body as unknown as { scheme: string; expiresAt: string; files: LicenceFile[] };
  const first = licence.files[0];
  return {
    files: licence.files.length,
    firstSizeBytes: first?.sizeBytes,
    firstSha256: first?.sha256,
    firstOnStore: first?.url.startsWith('/v1/downloads/'),
    scheme: licence.scheme,
    expiresAt: licence.expiresAt,
  };
}
```

```json input
["dracula"]
```

```json output
{
  "files": 4,
  "firstSizeBytes": 95957,
  "firstSha256": "14ab2b344927cbc375fae08b8e72d5e6b2c0b15e05c11c3fe2f5a0070810d5d7",
  "firstOnStore": true,
  "scheme": "aes-256-ctr",
  "expiresAt": "2026-01-01T00:10:00.000Z"
}
```

## Error handling

Every entry point reports a failure with `throw host.PluginError(code, message, options)`. A plugin of this kind may set only the reasons `cancelled` and `not-found`. It never throws `plugin-fault`. The plugin maps the store's answers the same way in all seven entry points, in one place, `src/status.ts`:

<!-- include: ../../../plugins/org.golpo.mockstore/src/status.ts typecheck manifest=../../../plugins/org.golpo.mockstore/manifest.json -->

| What went wrong | Throw | Where it happens |
| --- | --- | --- |
| No refresh token in storage, a rejected refresh, or a rejected code | `auth-required` | Every entry point that needs the account. The user signs in again. |
| The user closed the sign-in sheet | `auth-required` with the reason `cancelled` | `signIn` |
| The account does not own the title | `not-entitled`, no reason | `getDownload`. The host then offers to obtain the title. |
| The store does not know the title | `not-entitled` with the reason `not-found` | `getDetails`, `acquire`, `getDownload` |
| Not enough credits, or a title that no credit can obtain | `not-entitled`, detail in the message | `acquire`. Nothing is charged. |
| The store answers 429 | `rate-limited` with `retryAfterSeconds` from `Retry-After` | Every entry point |
| A 5xx, an answer you cannot read, or a transport failure | `network` | Every entry point. After `acquire` the outcome is unknown, and the host reads the balance again. |

The sample below calls `getDownload` for a title that the account does not own. The store answers 403, and the plugin turns it into `not-entitled` with no reason, so that the host offers the acquisition:

```ts run network=mock-store.golpo.test secureStorage=true entry=getDownload fixtures=../../../plugins/org.golpo.mockstore/fixtures
export async function getDownload(id: string): Promise<never> {
  const answer = await host.fetch(`https://mock-store.golpo.test/v1/titles/${encodeURIComponent(id)}/licence?quality=high`, {
    headers: { authorization: 'Bearer access-not-owned' },
    responseType: 'json',
  });
  if (answer.status === 403) throw host.PluginError('not-entitled', 'The account does not own this title');
  throw host.PluginError('network', `The store answered ${answer.status}`);
}
```

```json input
["moby-dick"]
```

```json error
{ "code": "not-entitled" }
```

Do not catch a `network` error that `host.fetch` makes, such as `offline` or `timeout`. Let it pass, because its reason helps the host. Never put a token, a key, a code, a confirmation token or a signed query string in a message or a log.

## Testing with the harness

A store-style plugin has more states than a single-capability plugin: signed out, signed in, expired, rate limited, not owned. Test them all with recorded fixtures, and never with the live store. The SDK runs your bundle in the same sandbox as the app, with the network replaced by the fixtures. Run these from the plugin folder:

```sh
npm run validate
npm run build
npm test
```

`npm test` runs the plugin's own tests. They use `bundlePlugin` and `MockHost` from the SDK, load the bundle in the harness and call the entry points. `MockHost` has a mock clock, a fake secure storage that a test can seed, and an `openSignIn` option that plays the sheet. In the repository, the mock store plugin has one test file for each entry point, plus tests for refresh and the error mapping.

The conformance suite adds the checks of the host: run `golpo-plugin test --conformance`. It builds the plugin and calls its entry points the way the host does. For a plugin with all three capabilities it runs the checks of each guide: [search.md](search.md), [account.md](account.md) and [source.md](source.md) list them. A `conformance.json` beside the manifest names the query, the id to download, the failures to expect and tokens to seed in secure storage. The suite needs no network. Each `host.fetch` request needs a fixture in `fixtures/`, or the call fails.

### The recorded fixtures

In the repository, the folder `plugins/org.golpo.mockstore/fixtures/` holds the recorded answers of the mock store, one file for each topic. A fixture pins the headers it names. The recorded ones pin `authorization` and `idempotency-key`, so a test proves that the plugin sends the token. Every access token, refresh token and code in them is replaced by a placeholder such as `access-download`. A script re-records the files from a service that runs on your machine. No fixture holds a real secret.

### Run the walkthrough with no network

Every `ts run` sample on this page runs on the SDK harness with these fixtures. The harness never uses the network: a request with no fixture fails the sample. To run them yourself you need a checkout of the repository. Run this in `packages/plugin_sdk/`, after `npm ci`:

```sh
npm run test:docs -- guides/combined
```

It compiles every sample against the SDK types, runs the `run` samples and compares each result with the page. It needs no running mock store and no network access. The tests of the plugin itself run with `npm test` in `plugins/org.golpo.mockstore/`.

## From development to release

A plugin built against a test store is not ready for the real one. These things change:

- **The host names.** Replace `mock-store.golpo.test` in `permissions.network`, in `permissions.signIn` and in the code. A release plugin lists the real hosts and nothing else.
- **The client id and the redirect.** Register your plugin with the real store. Use the store's client id. The callback address comes from `host.auth.callbackUrl`, so the plugin must not write it by hand.
- **The fixtures.** Record new fixtures from the real store with a test account. Replace every secret with `[REDACTED]` before you commit a file. Keep the tests that use them.
- **The key.** The mock store plugin is signed with a TEST ONLY key. Its private half is public in the repository, so anyone can sign with it. Never sign your plugin with a key from the repository. Make your own with `golpo-plugin keygen`. [publishing.md](publishing.md) explains the package, the key and the checklist.
- **The scheme.** Use what the real store offers. [source.md](source.md) says which content key schemes the host supports and what limits each has.
- **The audit.** Read [security.md](security.md) once more: a plugin that holds tokens and spends credits is the kind a review looks at first.

## Common mistakes

- **Treating the capabilities as separate plugins.** The three share one token store. Keep one token manager, and send every authenticated request through it.
- **Caching a licence or a signed address.** The host asks again after `expiresAt`. A cached answer makes it loop on a link that no longer works.
- **Reporting `'owned'` from a search answer.** Read the library. A wrong claim sends the user to a download that fails.
- **Showing a price.** Only credits exist. Do not put money, a currency or a purchase link into any field.
- **Charging without the token.** Never call the purchase endpoint when the confirmation token is missing or invalid. Use the token as the idempotency key.
- **Charging twice.** Send one purchase request for each call. After a failure the user retries with a new confirmation, so check the library first.
- **Forgetting the sign-in host in `permissions.network`.** The manifest is refused when a `permissions.signIn` host is not also a network host.
- **Logging a secret.** A token, a key, an IV, a code or a signed query string never goes into a log or a message.
- **Refreshing in parallel.** Two refreshes with one rotating token spend it twice and end the session. Keep one refresh in flight.
- **Throwing `plugin-fault` or an `Error`.** The host reports it as a fault with the reason `exception`, and it counts toward suspension.
- **Testing only against the live store.** Tests that need a network are slow, break by themselves and cannot test a failure. Record fixtures.
