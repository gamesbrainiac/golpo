# Fake search plugins

Declarative fixtures for the `unified-search` features (and reusable by
`book-acquisition` and `downloads`). They hold data only; no behaviour code.

Each `*.json` file has the manifest fields a plugin declares (`id`, `name`,
`version`, `apiVersion`, `capabilities`, `permissions`) plus a `fake` object that
tells a test double what to do:

- `fake.search.latencyMs`: how long the fake waits (on the injected fake clock)
  before it answers. Scenarios may override the name and latency through their
  steps, for example `the enabled search plugin "Slow Store" that answers after 2
  seconds`.
- `fake.search.outcome`: `results`, `reject` (with `error.code`, `reason` and
  `retryAfterSeconds` as the plugin API defines them), `never` (the call stays
  pending until cancelled) or `not-declared`.
- `fake.search.pages`: explicit pages (`items`, `nextPage`), or the generated form
  `pageSize`, `pageCount`, `tokens` and `itemTemplate` (`{n}` is the item number).
- `echoOf`: the item list is the named fixture's, re-keyed with `idPrefix`.
- `textResults`: results of a `texts` source (formats instead of availability).

| File | Plugin | Used for |
| --- | --- | --- |
| `fast-store.json` | Fast Store | quick answer, owned, free and credit items |
| `slow-store.json` | Slow Store | 2 second answer: incremental arrival, stale results |
| `hanging-store.json` | Hanging Store | never answers: the 15 second deadline |
| `failing-store.json` | Failing Store | `plugin-fault` |
| `rate-limited-store.json` | Limited Store | `rate-limited`, `retryAfterSeconds: 60` |
| `sign-in-store.json` | Members Store | `auth-required` |
| `duplicate-store.json` | Echo Store | the same books under other ids: duplicate hints |
| `paged-store.json` | Paged Store | three pages of 20, tokens `p2`, `p3`, null |
| `oversized-store.json` | Oversized Store | 500 items in one page |
| `invalid-store.json` | Invalid Store | every item fails validation |
| `hostile-store.json` | Hostile Store | markup title, off-allowlist cover |
| `texts-store.json` | Project Gutenberg | a `texts` source |
| `account-only-plugin.json` | Ledger Store | account only: never searched |
| `credit-store.json` | Credit Store | account with 3 credits, an owned book, credit, free, bare and 400-chapter titles |
| `empty-wallet-store.json` | Empty Wallet Store | signed in with 0 credits |
| `locked-store.json` | Locked Store | signed out; `auth-required` until sign-in |
| `refusing-store.json` | Refusing Store | `acquire` always rejects (`not-entitled`, `insufficient-credits`) |
| `drifting-store.json` | Drifting Store | balance falls 3 then 2 with no acquisition |
| `barter-store.json` | Barter Store | not credit-eligible: `barter` and `purchase` methods and a price |

## Account fixtures (book-acquisition)

The account fixtures add these `fake` keys; scenarios override the display name
(the spec says "Mock Store") and individual values through their steps.

- `fake.account`: `signedIn`, `displayName`, `balance`, `updatedAt`, `ownedIds`,
  optional `balanceSequence` (balance returned by successive refreshes), and for a
  signed-out plugin `outcome`/`error` plus `afterSignIn` (the account once signed in).
- `fake.details`: the `getDetails` answers (`id`, `title`, `authors`, `narrators`,
  `durationSeconds`, `sizeBytes`, `description`, `sampleUrl`, `acquireMethods`,
  `credits`, `price`, `chapterCount`, `chapters.generated` with `count`,
  `titleTemplate` and `overrides`).
- `fake.acquire` and `fake.getDownload`: `outcome` (`owned`, `pending`, `reject`,
  `never`, `descriptor`), `error` as in `fake.search`, `descriptor` (`{id}` is the
  title id) and `debitsCredits`.
- `fake.signInDomain` as in `sign-in-store.json`.

## Loading them

Implementing tasks read a fixture with `File('<fixtures>/fake_plugins/<name>.json')`
(resolve the directory as `manifest_validation_test.dart` does for
`fixtures/plugins`) and build a fake `PluginGateway` or `SearchSource` from the
`fake` object, driven by the injected fake clock. Step definitions pick a fixture by
the plugin name the scenario uses and override the display name when the scenario
names the plugin differently (the spec uses "Mock Store" for a generic plugin).
Keep new fixtures declarative: add fields here rather than code.
