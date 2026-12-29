---
title: Account guide
targets: "1.4"
---

# Account guide

This guide shows you how to write a [plugin](glossary.md#plugin) with the `account` [capability](glossary.md#capability). The [manifest](glossary.md#manifest) declares the capability. The capability needs four [entry points](glossary.md#entry-point): `signIn`, `signOut`, `getAccount` and `acquire`.

The guide targets [host API](glossary.md#host-api) 1.4. It builds one small plugin, included from `examples/account/`, and explains each part. If you have not made a plugin yet, do [getting-started.md](getting-started.md) first. Read [security.md](security.md) too, because an account plugin holds the user's tokens and spends their [credits](glossary.md#credit).

The tables below cover the fields you must get right. For every field and limit, see [entry-points.md](../reference/entry-points.md), [errors.md](../reference/errors.md), [host-api.md](../reference/host-api.md) and [limits.md](../reference/limits.md).

## When to use account

Use `account` when a store keeps an account for the user. Your plugin must be able to sign in to it, read its balance and obtain a title for credits. A plugin that only lists free titles does not need it.

Four things belong to the plugin. It makes the sign-in request to the store. It keeps the tokens. It reads the account. It sends the purchase request. Three things belong to the host. It shows the sign-in sheet. It shows the spending confirmation. It watches the credit balance.

The capability gives you two members of the host object that other plugins do not have: `host.auth` and, with `permissions.secureStorage`, `host.secureStorage`. The `account` capability usually comes with `search` and `source`, because a title must be found and downloaded as well as bought.

A plugin that declares `account` must export all four entry points. The types and the conformance suite refuse a plugin that leaves one out.

### What the app does today

The app has the sign-in sheet, the unverified-plugin warning, the credit balance checks and the spending confirmation. The Plugins screens install and remove plugins, and sign in and out. A book's screen shows the spending confirmation before `acquire` is called. Settings lists every acquisition.

Test `acquire` with the harness and the conformance suite first. They need no app and no store.

**Development only.** The Golpo repository has a mock store and a development build of the app that can reach it from an Android emulator. `tools/mock-store/README.md` in the repository says how to run both. The development build trusts a certificate made on your machine and reaches a store at a private address. The normal app refuses both. Never give a development build to a listener. A physical device needs a network set-up that this guide does not cover.

## Entry-point contract

Each entry point is an exported async function. The host calls one at a time for your plugin. A call has 30 seconds of wall-clock time and 2 seconds of CPU time. `signIn` and `acquire` have 120 seconds. See [limits.md](../reference/limits.md) for the rest.

### What the manifest needs

The manifest of an account plugin declares four things:

- The capability `account`.
- `permissions.signIn`: a list of the exact hosts where the user types the password. It must not be empty, and it must be absent without the capability. A wildcard is refused.
- `permissions.network`: it must cover every `permissions.signIn` host, and the host of the store's API.
- `permissions.secureStorage: true`, so that the plugin can keep tokens.

The manifest of the example is:

<!-- include: ../examples/account/manifest.json -->

`src/golpo-grants.d.ts` repeats the grants, as `golpo-plugin init` writes it. `definePlugin` checks the two against each other. Without the grants, `host.auth` and `host.secureStorage` are not there.

### `signIn()`

The host calls `signIn` with no arguments when the user chooses to sign in. You return nothing, or an account summary. The host then reads the account with `getAccount`, so most plugins return nothing.

The usual body has five steps:

1. Make a `state` value and a PKCE verifier with `host.crypto`.
2. Open the host's sign-in sheet on the store's page with `host.auth.openSignIn`.
3. Check that the answer carries your `state`.
4. Exchange the `code` for tokens with `host.fetch`.
5. Keep the tokens in `host.secureStorage`.

#### The sign-in sheet

`host.auth.openSignIn({ url, captureCookies })` opens a sheet that the host owns. Your plugin never sees the page, the password or any other cookie. The call resolves only when the page goes to your callback address.

The `url` must use `https` on port 443, have no user name and have at most 4096 characters. Its host must be exactly one entry of `permissions.signIn`. A subdomain does not match. Any other `url` rejects with `plugin-fault`, and no sheet opens.

Without `captureCookies` the sheet is the platform's own sign-in session. Golpo never sees the page. With a list of cookie names the sheet is Golpo's isolated web view, and the answer carries those cookies from your sign-in hosts. Most OAuth stores need no cookie.

Open the sheet from `signIn`, never from `acquire`. While `acquire` runs, no sheet opens. See [An expired session during a purchase](#an-expired-session-during-a-purchase).

The call waits for the user. Its deadline is paused while the sheet is open, for at most 15 minutes. Only one sheet is open in the whole app. A second request is refused at once.

#### The callback address

Send `host.auth.callbackUrl` to the store as the OAuth redirect address, exactly as given. It is a string, not a function. It differs by app edition and by plugin id:

| Edition of the app | `host.auth.callbackUrl` |
| --- | --- |
| Store | `golpo-plugin://callback/<plugin id>` |
| Open | `golpo-open-plugin://callback/<plugin id>` |

Listeners can install your plugin in both editions, so register both addresses with the store as redirect addresses. For the example plugin these are `golpo-plugin://callback/org.example.account` and `golpo-open-plugin://callback/org.example.account`. With only one of them registered, sign-in fails in the other edition.

Some stores take only one redirect address for each client. Then register a second client for the other edition, and pick the client id by the start of `host.auth.callbackUrl`. If you can register only one client, tell your listeners which edition can sign in.

Do not build the address yourself. Read it at run time. The sheet completes only when the page goes to exactly this address, with an optional query or fragment. Another plugin's address, or the other edition's address, does not complete it.

This sample reads the address on the SDK harness, which acts as the store edition:

```ts run entry=redirectAddress manifest=../examples/account/manifest.json
export async function redirectAddress(): Promise<string> {
  return host.auth.callbackUrl;
}
```

```json output
"golpo-plugin://callback/org.example.account"
```

#### State and PKCE

The answer to the sheet arrives through the system on a custom scheme. On Android another app can register the same scheme and be offered the redirect. Two values protect you, and you make both with `host.crypto`:

- `state`: a random value that you send and then compare with the one in the answer. A mismatch is a failure, not a retry.
- The PKCE verifier and its challenge. The challenge is the SHA-256 of the verifier, sent with `code_challenge_method=S256`. You send the verifier only in the code exchange.

`host.crypto.randomBytes` and `host.crypto.sha256` return standard base64. OAuth wants base64url without padding, so replace `+` with `-` and `/` with `_`, and drop the `=`. Never use `Math.random` for these values. The [sandbox](glossary.md#sandbox) seeds it from the clock, so its values are guessable.

This sample makes the three values and reports their lengths:

```ts run entry=makeSignInValues manifest=../examples/account/manifest.json
const base64url = (b64: string): string => b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

export async function makeSignInValues(): Promise<{ state: number; verifier: number; challenge: number }> {
  const state = base64url(await host.crypto.randomBytes(16));
  const verifier = base64url(await host.crypto.randomBytes(32));
  const challenge = base64url(await host.crypto.sha256(verifier));
  return { state: state.length, verifier: verifier.length, challenge: challenge.length };
}
```

```json output
{ "state": 22, "verifier": 43, "challenge": 43 }
```

#### The warning for unverified plugins

A plugin that you publish has the `unverified` [trust level](glossary.md#trust-level). The host shows its own warning before every sign-in sheet of such a plugin. It says that Golpo has not verified the plugin, and that the plugin will see the account the user signs in to. The user also sees a warning when they install the plugin. See [security.md](security.md) and [limits.md](../reference/limits.md) for the wording.

You cannot hide, skip or detect the warning. No argument, setting or manifest field turns it off. If the user cancels it, your call ends as if they had closed the sheet.

### Tokens in secure storage

Keep every token in `host.secureStorage`. Keys use the characters `A-Z a-z 0-9 _ -` and have at most 64 characters. A value has at most 8 KiB, and you may keep 32 entries. The example keeps three values:

| Key | Holds |
| --- | --- |
| `access_token` | The bearer token for requests. |
| `refresh_token` | The long-lived token that gets a new access token. |
| `access_expires_at` | When the access token ends, as milliseconds since 1970 in a string. |

Never put a token in `host.storage`, a setting, a log, an error message or a result. See [security.md](security.md) for the rules and for what the host hides.

Write the refresh token first and the access token second. A crash between the two then leaves a good refresh token and an old access token. The next call finds the old one stale and refreshes. The other order can leave a new access token and a spent refresh token.

### Refresh and rotation

An access token is short-lived. A store usually also rotates the refresh token: each refresh spends the old one and returns a new one. Your plugin must handle both.

Route every authenticated request through one function. The example calls it `authorisedFetch`. It follows these rules:

1. With no refresh token in storage, it fails with `auth-required` and sends no request.
2. It refreshes before the request when the access token has less than 30 seconds left.
3. It sends the request. On a 401 it refreshes once and sends the same request again once. A second 401 is `auth-required`.
4. It keeps one refresh in flight. A call that needs a refresh while one runs waits for that one, so a burst sends one refresh request.
5. It stores the rotated refresh token before it uses the new access token.

A refresh that the store rejects with 400 or 401 means the session is over. Remove the tokens and fail with `auth-required`. A refresh that fails in transport, for example offline, tells you nothing about the session. Remove nothing and let the `network` error from the host pass through. The next call tries again.

The sandbox has no timers, so there is no background refresh. The token is refreshed by the call that needs it.

### `signOut()`

The host calls `signOut` with no arguments when the user signs out. You return nothing, and the host ignores the result. Remove every token you hold. If the store has a revoke endpoint, call it.

After `signOut` returns, fails or times out, the host wipes your secure storage. It does this even when your call failed, so a plugin cannot keep tokens the user asked to remove. The wipe leaves `host.storage` and the settings alone. Keep the plugin correct without the wipe: the example removes its own keys.

### `getAccount()`

The host calls `getAccount` with no arguments after a sign-in, when it refreshes the account, and before and after every `acquire`. You return a summary:

| Field | Type | Rule |
| --- | --- | --- |
| `signedIn` | boolean | Required. A missing or non-boolean value rejects the whole result. With `false` the host ignores the other fields. |
| `displayName` | string | Optional. At most 200 code points. A bad value is dropped. |
| `creditBalance` | integer | Optional. 0 or more. A bad value is dropped. |
| `ownedCount` | integer | Optional. 0 or more. A bad value is dropped. |

With no session, return `{ signedIn: false }` without a request and without an error. A session that the store no longer accepts is the `auth-required` error of the token manager.

`creditBalance` is the number of credits the user can still spend. `ownedCount` is how many titles the account already holds. The host shows both. The first one matters most, as the next section explains.

Return the same `displayName` in every signed-in answer for the same account. The host knows an account only by this name. When the name differs from the last read, the host takes it for another account, and every confirmation the user gave before is void. Nothing is spent, and the user has to confirm again. A name that changes on every read makes every spend fail. Do not put a balance, a date or a greeting in it. Do not send the name in one answer and leave it out in the next. If the store gives no stable name, leave the field out every time.

Report `creditBalance` in every signed-in answer, from the store's live data, as a whole number of credits. Always use the same unit and the same source. Do not report a cached or rounded value.

### `acquire(id, method, options)`

The host calls `acquire` only after the user has confirmed the title and its cost. It sends three arguments:

| Argument | Type | What it holds |
| --- | --- | --- |
| `id` | string | The id of the title, as `search` returned it. |
| `method` | string | Always `credit`. The host refuses any other value before it calls you. |
| `options.confirmationToken` | string | The host's record of the user's confirmation. See below. |

You return `{ status }`: `owned` when the title is now the user's, or `pending` when the store has not finished. The result cannot carry the cost or the balance.

#### The confirmation rule

The host shows the confirmation sheet for every spend. It names the title, your plugin and the exact number of credits. No setting of the app or of your plugin skips the sheet. The host calls `acquire` only after the user taps.

Money purchases are unsupported: there is no purchase with money anywhere in the plugin API. A title is free, owned or available for credits, and there is no price. A store that sells only for money cannot be used with `acquire`.

The cost is the one your plugin reported. A title can be confirmed only when its details show the `credit` method and a credit cost from 1 to 1000. Charge exactly that cost, once, for that title.

The confirmation token has these rules:

- It has 22 base64url characters.
- It is single-use. The host never calls `acquire` again with the same token, whether the call worked or failed.
- It expires 60 seconds after the user's tap, and it is good for one title of one plugin.
- A retry that the user starts after a failure goes through a new confirmation and carries a new token.

Use the token as the store's idempotency key, for example in an `Idempotency-Key` header. Then a repeat of the same request, such as the one resend after a 401, can never charge twice. Do not charge a call that has no usable token.

#### An expired session during a purchase

The user confirms a spend for the account that is signed in at that moment. If a sign-in sheet opened during the purchase, the user could sign in to another account, and that account would pay. So the host refuses `host.auth.openSignIn` while `acquire` runs. It rejects with `auth-required` reason `sign-in-during-acquire`, and no sheet opens. This holds for every plugin, whatever `apiVersion` it declares.

When the session has expired, or the store wants a new sign-in for a purchase, do this:

1. Refresh the token if you can. A refresh keeps the same account and needs no sheet.
2. If you cannot, throw `auth-required` before you charge anything.

The purchase then ends, and nothing is spent. The app offers the sign-in and calls your `signIn`. After that the user confirms again, and `acquire` gets a new token. Throw `auth-required` from `acquire` only when you know that nothing was charged.

#### What the host checks about the balance

Around every `acquire` the host reads the account twice. It calls `getAccount`, calls `acquire`, and calls `getAccount` again, even when `acquire` failed. It compares each balance with the credits the user confirmed.

| What the host sees | What happens |
| --- | --- |
| A drop that confirmed spends explain | Nothing. |
| A higher balance | It becomes the new baseline. The host never suspends for it. |
| A drop with no confirmed spend, or a larger drop than confirmed | The host suspends the plugin and raises an alert that says how many credits were used. |
| No balance, or `signedIn: false` | The host compares nothing. |

A suspended plugin gets no calls until the user turns it back on. If the first read fails, the host does not call `acquire`. If a store bills late, it must show the charge within one hour of the confirmation.

Make no other spend. Do not buy, renew or top up through `host.fetch` from any entry point. The host cannot see inside such a request, and the drop looks the same as a plugin that charges without asking. [security.md](security.md) explains this residual risk.

## Worked example

The example plugin signs in to a sample shop at `shop.example.org`. It lives in `docs/plugins/examples/account/` in the [Golpo repository](https://github.com/gamesbrainiac/golpo) and has its own manifest, fixtures, conformance file and tests:

```text
examples/account/
  manifest.json
  package.json
  tsconfig.json
  conformance.json
  fixtures/service.json
  src/index.ts
  src/golpo-grants.d.ts
  test/account.test.ts
```

Here is the whole plugin. The page runs it on the SDK harness. It calls `getAccount` with an empty secure storage, so no user is signed in. The call and its result follow the code:

<!-- include: ../examples/account/src/index.ts run entry=getAccount manifest=../examples/account/manifest.json fixtures=../examples/account/fixtures -->

```json output
{ "signedIn": false }
```

Read the plugin in six parts.

**The helpers.** The sandbox has no `btoa`, `URL` or `URLSearchParams`. `base64url`, `form` and `queryParam` do those small jobs by hand.

**The sign-in.** `runSignIn` makes `state` and the PKCE values, opens the sheet and checks `state` first. It tells a refusal at the store apart: `access_denied` becomes `auth-required` with the reason `cancelled`. Every other failure is `auth-required` with the detail in the message. The message holds no code, verifier or token.

**The storage.** `store` writes the refresh token, the access token and the expiry, in that order.

**The token manager.** `refreshOnce`, `refresh` and `authorisedFetch` are the rules of the section "Refresh and rotation". `refresh` shares one promise between callers, and clears it when the refresh settles, whether it worked or not.

**The account.** `getAccount` returns early when no refresh token is stored. Otherwise it sends one request and maps the answer to the summary. It leaves out a field that is not valid, instead of failing.

**The purchase.** `acquire` checks the method and the token before any request. It sends one purchase request with the token as `idempotency-key`. After a 5xx it does not send the request again, because the outcome is unknown. The next section explains why.

A fuller example is the mock store plugin, a development-only plugin in `plugins/org.golpo.mockstore/src/` of the repository. It adds a check of the library before a retry: a title the account already owns resolves as `owned` without a purchase request. Read `signin.ts`, `tokens.ts`, `account.ts` and `acquire.ts`.

### Refreshing an expired token

The tests of the example run the refresh with an expired token. They seed secure storage with a token whose expiry has passed, call `getAccount` and read the host calls. They show these facts:

- The plugin sends one refresh request, then one account request, and no other.
- The first `secureStorage.set` writes the rotated refresh token. It comes before the first request that carries the new access token.
- A 401 with a token that looked good gives a refresh and one new request. A second 401 is `auth-required`.
- A refresh that the store rejects removes the tokens. A refresh that fails offline keeps them.

## Error handling

A plugin reports a failure with `throw host.PluginError(code, message, options)`. The host knows five codes. The tables in [errors.md](../reference/errors.md) show what the host does for each.

An account plugin may set only the reasons `cancelled` and `not-found`. It never throws `plugin-fault`. For any other failure, pick the nearest of the other codes and put the detail in the message. The host cuts the message to 200 characters and hides secrets in it.

| What went wrong | Throw | What the host does |
| --- | --- | --- |
| The user closed the sheet or refused at the store | `auth-required` with the reason `cancelled` | The sign-in ends. This is not a fault. |
| Signed out, an expired session, a rejected refresh or code | `auth-required` | The call fails. The user must sign in again, so say so in the message. |
| Not enough credits | `not-entitled`, detail in the message | The acquire fails. Nothing is charged. |
| The title is not for sale | `not-entitled` with the reason `not-found` | The acquire fails. |
| No usable confirmation token, or a method other than `credit` | `not-entitled` | The acquire fails with no request sent. |
| The store answers 429 | `rate-limited` with `retryAfterSeconds` from `Retry-After` | The host does not call the entry point again until that time has passed. |
| A 5xx, a transport failure or an answer you cannot read | `network` | The call fails. After `acquire` the outcome is unknown, and the host reads the balance again. |

Some errors are the host's, and your code cannot set them. `host.auth.openSignIn` rejects with `auth-required` reason `sign-in-unavailable` when no sheet can be shown, and with reason `sign-in-during-acquire` when `acquire` made the call. It rejects with `rate-limited` reason `sign-in-busy` when another sheet is open. A `url` off your `permissions.signIn` list rejects with `plugin-fault`, and that counts toward suspension. Let these errors pass through. `host.secureStorage` rejects with `rate-limited` reason `secure-storage-locked` while the keychain is locked.

A request that fails inside `host.fetch` rejects with a `network` error that the host made, with a reason such as `offline` or `timeout`. Let it pass through. Do not catch it and throw a new one.

After a failed or timed-out `acquire` the store may still have charged. The host reads the balance again and explains a drop by the confirmation. Your plugin must not send a second purchase request in the same call. The user's retry is a new confirmation with a new token. Before that retry's request, check whether the title is already owned.

Do not put a token, a code, a verifier or a confirmation token in a message. Do not throw `plugin-fault` or a value that is not a `host.PluginError`. The host reports both as a fault with the reason `exception`. A plugin that makes 5 faults within 10 minutes is suspended.

## Testing with the harness

The SDK runs your bundle in the same sandbox as the app, with the network replaced by recorded fixtures. Run these commands from the plugin folder:

```sh
npm run validate
npm run build
npm test
```

`npm test` runs `golpo-plugin test --conformance`. It builds the plugin, calls the entry points the way the host does, and judges the answers with the app's own rules. It needs no network. The checks for `account` are:

| Check | What it holds the plugin to |
| --- | --- |
| `account.entry-points` | All four entry points are exported. |
| `account.result-shape` | Each answer passes the app's validators. A rejection fails. A dropped field is a warning. |
| `account.error-taxonomy` | Failures are `host.PluginError` with one of the four codes you may throw. |
| `account.limits` | No CPU, time, memory or size limit is hit. |
| `account.sign-in` | `signIn` opens the sheet on a `permissions.signIn` host and leaves the account signed in. |
| `account.sign-out` | After `signOut` and the wipe of secure storage that the app does, `getAccount` reports signed out. |
| `account.acquire-idempotency` | A repeat of `acquire` with the same token sends the same charging request. |
| `account.acquire-requires-token` | A call with an empty token sends no charging request. |

A warning on `account.result-shape` says that `getAccount` reported no `creditBalance`. The host cannot check a spend without it.

The suite answers `openSignIn` itself, with the callback address and a query that `conformance.json` names. The query cannot carry your random `state`, so a plugin that checks `state` cannot finish a suite sign-in. The example sets `account.signIn` to `false` in `conformance.json`. The check then reports that `signIn` was not exercised. Test the sign-in in your own tests, as the example does. The file also seeds secure storage with tokens, so `getAccount` and `acquire` run signed in:

<!-- include: ../examples/account/conformance.json -->

Each `host.fetch` request needs a fixture in `fixtures/`, or the call fails. A fixture pins the headers it names. The example's fixtures pin `authorization` and `idempotency-key`, so they prove that the plugin sends the token. Replace a secret in a recorded fixture with `[REDACTED]` to match any value. Check each fixture before you commit it.

A `host.fetch` call with `responseType: 'json'` rejects with `network` reason `invalid-json` for an empty body. Give every fixture of such a request a JSON body, as a real store does.

The conformance suite judges only the calls that `conformance.json` and the fixtures reach. The example has its own tests in `test/account.test.ts`. They use `bundlePlugin` and `MockHost` from the SDK. `MockHost` gives you a mock clock, a fake secure storage that you can seed and read, and an `openSignIn` option that plays the sheet. During `acquire` it refuses the call as the app does. They check the sign-in values, the state check, the cancel, signed-out answers, refresh and rotation, the 401 retry, the wipe and the purchase mapping. Copy the pattern for your own plugin: add `vitest` to your project and run `npx vitest run`.

A test cannot show the real sheet, the warning or the confirmation. Those belong to the host. Install the plugin in the app to see them. Sign in once in each edition, because each uses its own callback address.

## Common mistakes

- **Checking no `state`.** Another app can be offered the redirect on Android. Compare `state` before you use the code, and never retry on a mismatch.
- **Making secrets with `Math.random`.** The sandbox seeds it from the clock. Use `host.crypto.randomBytes`.
- **Opening the sign-in sheet from `acquire`.** The host refuses it. Throw `auth-required` before you charge, and the app offers the sign-in.
- **Building the redirect address by hand.** The address differs by edition. Send `host.auth.callbackUrl` as given.
- **Registering one callback address.** Sign-in then works in one edition only. Register both.
- **Leaving a sign-in host out of `permissions.network`.** The manifest is refused. Every `permissions.signIn` host must be matched by a network entry.
- **A `url` on a subdomain.** The host of the `url` must be exactly one entry of `permissions.signIn`.
- **Keeping tokens outside secure storage.** A token in `host.storage`, a setting or a log can leak. Use `host.secureStorage`.
- **Storing the access token before the refresh token.** A crash can leave a spent refresh token. Store the rotated refresh token first.
- **Refreshing in parallel.** Two refreshes spend the same refresh token twice, and the second fails. Share one promise.
- **Removing the tokens after a transport failure.** An offline refresh says nothing about the session. Keep the tokens and let the `network` error pass.
- **Sending the purchase request twice.** A resend after an unknown outcome can charge twice. Send one request per call and key it with the token.
- **Charging without a token.** Do not trust that the host always sends one. Refuse the call with `not-entitled` and send nothing.
- **A `displayName` that changes.** The host takes another name for another account and voids the user's confirmation. Return the same name on every read, or never return one.
- **Reporting a rounded or cached balance.** A balance that differs from the store's live one can look like a hidden spend. Report the live whole number.
- **Charging outside `acquire`.** The host cannot see such a request. It will find the drop later and suspend the plugin.
- **Throwing `plugin-fault`.** Use `not-entitled` for "not enough credits", with the detail in the message.
- **Asking for JSON from an answer with no body.** `responseType: 'json'` rejects an empty answer with `network` reason `invalid-json`. Check the status first when the store may answer with no body.
