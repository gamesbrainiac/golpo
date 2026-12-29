# Acquisition

An acquisition is how a title moves from a plugin's store to the user's library. This page describes what the app does, in order. The requirements are in `openspec/changes/add-search-and-downloads/specs/book-acquisition/spec.md`; the scenarios that check them are in `features/book-acquisition/`. The plugin side of the same calls is in [plugins/guides/account.md](plugins/guides/account.md).

## What an acquisition is

The user taps the primary action on a book's detail screen. Three things can follow:

- The title is already in the library, or the store says the user owns it. The app downloads it. Nothing is spent.
- The title is free. The app downloads it. Nothing is spent, and no confirmation is shown.
- The title costs credits. The app shows a confirmation. Only a tap on Confirm can spend credits, and the app calls the plugin's `acquire` once.

Golpo supports no purchase with money. A plugin has no money acquisition method and no price field. The app drops any price or currency it finds in the details.

## States

The controller (`packages/golpo_core/lib/acquisition/acquisition_controller.dart`) moves through these states. The names are the ones the feature files use.

| State | Meaning |
| --- | --- |
| `loading` | Details are being fetched. The header from search is already shown. |
| `ready` | Details are loaded. The primary action is one of: play, download, or spend credits. |
| `not-found` | The store no longer lists the title. |
| `offline` | No network. Nothing is started. |
| `error` | Details could not be loaded. The screen offers retry. |
| `checking` | A credit tap was made. Fresh details and balance are being fetched. No sheet yet. |
| `confirming` | The host confirmation sheet is open. Nothing is spent. |
| `confirmed` | The user tapped Confirm. The audit row is written. The plugin has not been called yet. |
| `acquiring` | The one `acquire` call is in flight. |
| `verifying` | The store said "owned". The app checks it with `getDownload`. |
| `entitled` | `getDownload` verified the title. The download starts. |
| `download-added` / `download-retry` / `download-rejected` | The download step's result. See "Hand-over to downloads". |
| `unverified` | The store said "owned" but `getDownload` did not confirm it. |
| `pending` | The store is still granting the title. The app checks again on a schedule. |
| `still-waiting` | The schedule ended without confirmation. "Check again" is offered. |
| `refused` | The store refused cleanly: not enough credits, not available, or rate limited. Nothing was spent. |
| `uncertain` | The call was sent but no clear answer came back. The app checks the balance and `getDownload`. |
| `sign-in-required` | The store needs the user to sign in first. |

## The confirmation

### When it is shown

A tap on a credit spend always opens the confirmation. Free and owned titles never show it. There is no setting, in the app or in a plugin, that skips it, and no inline or one-tap mode. The test `confirmation_test.dart` enumerates the controller's public members, and `app/test/features/book_detail/confirm_flow_test.dart` scans the app for any stored choice that could skip it.

Before the sheet opens, the app fetches details and the account again if the copy it holds is older than 60 seconds. If the cost has changed, the sheet shows the new cost and the words "Cost changed". If the title can no longer be bought, the sheet does not open and the matching state shows instead.

### What it shows, and where each value comes from

The sheet is `SpendConfirmationSheet` (`app/lib/features/plugins/confirm/spend_confirmation_sheet.dart`). It is built by the controller and shown by the app. Each value has one source:

| On the sheet | Source | Trusted as |
| --- | --- | --- |
| Trust badge (first-party or unverified) | The host's own record of the installed plugin | Host-owned. Never a plugin string. Unknown plugins count as unverified. |
| Plugin name, in the question | The name in the plugin's manifest | Host-read. Plain text. |
| Title, in the question | The plugin's details | Plugin text, shown as plain text and cut to a few lines. |
| Cost, in the question and the button labels | The plugin's details, checked by the cost authority: a whole number from 1 up to the host limit | Validated. Invalid cost means no spend. |
| "Your balance: N credits. After this: M credits." | The account refresh made just before the sheet | Plugin-reported number, checked by the host. |
| "Cost changed" | Host string | Host-owned. |
| "You may already have been charged. Check your account first." | Host string, shown after an uncertain outcome | Host-owned. |

The question reads, for example, "Use 1 credit for Dracula from Mock Store?". The screen reader reads the cost first. Cancel has focus when the sheet opens. Confirm stays disabled for 600 ms after the sheet appears, so a tap meant for the screen underneath cannot spend.

### One path

Only one path reaches a plugin's `acquire` call. The app's `HostPluginBookActions.spendCredits` (`app/lib/features/book_detail/plugin_book_spend.dart`) calls `tapPrimaryAction`, shows the sheet, calls `confirm`, and then `acquire`. `resumeConfirmation` uses the same flow. The core `confirm()` is the only code that makes a spend approval. An approval is a single-use token. It is bound to the plugin, the book, the cost shown, and the details it was shown for. It expires after 60 seconds.

### Double taps and cancel

- Nothing is spent before the user confirms. A tap on the primary action, a fetch of details, a balance refresh and an open sheet do not call `acquire`.
- Confirm is one-shot. A second tap, while the first is running or after it, returns nothing. The result is one audit row, one token and one `acquire` call.
- Cancel, a tap outside the sheet, Back, a swipe down, or leaving the screen with the sheet open spends nothing. The app records a `cancelled` row. Cancelling while the cost is still being checked records nothing, because no sheet was shown.
- Offline at the tap: no sheet and no row. The screen says "You are offline".

## After confirmation

### The plugin call

The app calls the plugin's `acquire` once, with the token. The app never calls it again for the same confirmation. The plugin host's deadline for `acquire` is 120 seconds (`packages/golpo_plugin_host/lib/src/policy.dart`). A timeout reaches the app as a `plugin-fault` with reason `timeout`.

| What the store answers | What the app does | Audit row |
| --- | --- | --- |
| Owned | Checks with `getDownload`. If it confirms, the title is entitled and the download starts. If not, `unverified`. | `completed`, or `unverified` |
| Already owned | Checks with `getDownload`. Nothing was spent. | `failed` (code `not-entitled`, message `already-owned`) when verified; `unverified` otherwise |
| Pending | Starts the pending checks (see below). Never calls `acquire` again. | stays `pending` |
| Not enough credits, not found, other `not-entitled` | Refreshes the balance and shows the refusal. | `failed` |
| Sign-in needed | Ends signed out. The user signs in, then taps again. | `failed` with `auth-required` |
| Rate limited | Shows "The plugin is busy". When the store gave a waiting time (over zero, up to an hour) it adds "Try again in 40 seconds" (minutes for a long wait), keeps "Try again" off until then and says the wait once to a screen reader; any other waiting time is ignored. "Try again" asks for a new confirmation. | `failed` with `rate-limited` |
| Refused before the call left (for example a queue full, or an invalid method) | Shows the generic sentence. Retry asks for a new confirmation. | `failed` with the code |
| No answer after the call was sent: timeout, network, a crash, or the plugin was removed, turned off or paused meanwhile | Treated as uncertain. See below. | `unknown` |

A refusal before the call was sent is never uncertain. A clean refusal is never followed by a second call.

### Uncertain outcomes

If the call was sent and no clear answer came back, the app does not guess. It records `unknown`, refreshes the balance, and asks `getDownload`. The title counts as owned only when the balance went down and `getDownload` confirms it. Otherwise the screen says "We could not confirm whether this went through", and the next sheet for this book carries the duplicate warning. The warning stays after restarts, because it is read from the audit rows.

An update does not stop a running spend. The old version finishes the call, and its answer counts. If the app is killed in the middle of a spend, the row stays `pending`. On the next open of the book the app checks it like a pending acquisition and offers no second spend.

### Pending acquisitions

The store may answer "pending". The app checks `getDownload` at 2, 6, 14, 30, 60, 90 and 120 seconds after the answer. The waits double up to 30 seconds, and the checks stop at 2 minutes. Then the screen says "Still waiting" with "Check again". "Check again" makes one check. The pending checks never call `acquire`. They are in memory in the app's `PendingAcquisitions` service (`packages/golpo_core/lib/acquisition/pending_acquisitions.dart`), so leaving the screen does not stop them. If the app is closed, the audit row stays `pending`. On the next open of the book, the app checks again. It does not spend again.

### Hand-over to downloads

When the title is the user's, the app asks the plugin for the download descriptor through `getDownload`. It checks the descriptor before anything is stored. A descriptor that fails the checks stores nothing: no download entry and no key. Otherwise the download is queued in the download manager, and the pending watch is forgotten. The result is one of:

- "Added to downloads".
- "This book is available. Download will retry." with "Download now". The acquisition succeeded but queuing failed. "Download now" repeats only the download step. It never spends again.
- "This download is not valid and was not added."

Cancelling a download while the finished book is being handed to the library does not undo the hand-off. The book stays, and the app says it had already finished.

## Audit record

The audit store (`packages/golpo_core/lib/acquisition/audit_store.dart`, Drift implementation `drift_audit_store.dart`) keeps one row per attempt in the `acquisition_attempts` table of the library database.

### What is recorded, and when

- A row is written when the user confirms, before the call is sent. It is `pending`.
- It is resolved in the same flow to `completed`, `failed`, `cancelled`, `unknown`, or `unverified`. A resolved row never changes again.
- A row holds: an id, the plugin id, the plugin's name at the time, the item id, the book title, the method (`credit`), the cost, the confirmation kind (always `sheet`), the outcome, an error code, a short error message, the start and finish times, and the library book id for a completed attempt.
- The plugin name, title and message are passed through the plugin log's redactor before they are stored, and the message is cut to 300 characters.

### What is never recorded

- Tokens, cookies, headers, response bodies and URLs. The table has no column for them, and a test checks the schema.
- Anything that is not a short redacted string. A bearer token in a message is removed before the row is written.

### Retention

Rows are never deleted. Nothing in the app or the store removes them, and removing a plugin does not touch its rows. The table has no foreign key to any plugin or book, so the history survives both. The limits are display limits only: Settings lists the 200 newest records, and a plugin's detail screen lists the 20 newest (`AcquisitionHistoryLimits` in `packages/golpo_plugin_host/lib/src/policy.dart`). The rest stay in the store.

### Where the user sees it

- **Settings > Acquisition history** (`app/lib/features/settings/acquisition_history_screen.dart`): every plugin's records, newest first, grouped by plugin. A plugin that is no longer installed keeps its group, headed by its stored name and "(removed)".
- **The plugin's detail screen** (`app/lib/features/plugins/detail/plugin_acquisition_history.dart`): its 20 newest records.

Each record is one sentence, for example "5 March, Dracula, 1 credit, completed", with the error code when there is one.

### Backups

- The library backup export does not include the audit rows. No backup section is registered for `acquisition_attempts`, so `sections/` holds the library, progress and settings sections and the bookmark and companion text sections, and nothing for acquisitions.
- The operating system's own backup is a different matter. The Android backup rules exclude only the secure storage files (`app/android/app/src/main/res/xml/backup_rules.xml` and `data_extraction_rules.xml`), so the database file, and with it the audit rows, can be included. The iOS build does not exclude the database from backup.

## Security properties and the tests that prove them

| Property | Proof |
| --- | --- |
| Nothing is spent before Confirm | `packages/golpo_core/test/acquisition/confirmation_test.dart` ("cancel twice or outside the sheet records one row", "cancel while the cost is being checked: no sheet, no row"); `features/book-acquisition/host-owned-confirmation-before-spending.feature` ("Cancel spends nothing") |
| One confirmation path, no skip setting | `confirmation_test.dart` ("the controller has no other public member than these", "no setting, parameter or name suggests skipping"); `app/test/features/book_detail/confirm_flow_test.dart` ("the app stores no setting that could skip it"); `features/book-acquisition/confirmation-cannot-be-skipped.feature` |
| Double tap spends once | `confirmation_test.dart` ("double tap on Confirm: one approval, one row, one token"); `packages/golpo_core/test/acquisition/acquire_test.dart` ("double-tapped confirm and doubled acquire make one call") |
| One `acquire` per confirmation, never repeated | `acquire_test.dart` ("a second acquire with the same approval sends nothing", "concurrent calls make one call"); `packages/golpo_core/test/acquisition/pending_test.dart` ("exactly one acquire call on every pending path") |
| Token is single-use, 128 random bits, bound to the title and cost | `confirmation_test.dart` ("expires after the lifetime", "the default token is 128 random bits, base64url, never repeated"); `acquire_test.dart` ("an approval of another controller (another title) is refused") |
| Uncertain outcomes are not treated as failures | `acquire_test.dart` ("timeout on the clock: unknown, balance refreshed, message", "network after sending and a throwing port are uncertain", "balance dropped but getDownload refuses: still uncertain"); `packages/golpo_plugin_host/test/gateway/spend_generation_test.dart` ("while the plugin spends") |
| Cost comes from details only, never the search badge | `packages/golpo_core/test/acquisition/cost_authority_test.dart`; `features/book-acquisition/cost-comes-from-details-only.feature` |
| No money purchase, no price | `features/book-acquisition/no-money-purchase-actions.feature`; `cost_authority_test.dart` |
| Host-owned trust badge and plugin name | `app/test/features/plugins/confirm/spend_confirmation_sheet_test.dart` |
| Audit holds no secrets; messages redacted and cut | `packages/golpo_core/test/acquisition/audit_store_test.dart` ("the table has no column that could hold a secret", "a bearer token in a message is redacted before storage", "a very long message is cut") |
| History survives plugin removal | `audit_store_test.dart` ("records survive deleting the plugin registry rows", "the table has no foreign key"); `app/test/features/settings/acquisition_history_test.dart` |
| Pending checks never spend | `pending_test.dart` ("the poller is built without an acquire port", "disposing the service stops every watch") |
| Hand-over never spends again; rejected descriptors store nothing | `packages/golpo_core/test/acquisition/enqueue_test.dart`; `app/test/features/book_detail/download_start_test.dart` |
| A plugin that drops its balance without a confirmed spend is suspended | `packages/golpo_plugin_host/test/gateway/credit_ledger_test.dart` |
| Sign-in never spends | `packages/golpo_core/test/acquisition/signin_handoff_test.dart` |

The scenarios in `features/book-acquisition/` are run by `make bdd`: the domain ones by `packages/golpo_core/test/bdd`, the widget ones from `app/test/bdd/features/book-acquisition`.

## Known limits and accepted risks

- **A store can charge outside Golpo.** A plugin calls its store directly, and no host control can stop that. The host compares the credit balance before and after each account call. An unexplained drop suspends the plugin and alerts the user, and a drop larger than the confirmed spend does the same for the excess. A confirmed spend that the store bills late is covered for a set window (`creditLateBillingWindow`). The user can turn the plugin back on. The residual risk: the balance is the plugin's own report, so a plugin that lies about its balance, or spends through its own network calls, is not caught. The ledger catches an honest report of a spend larger than the user confirmed. Decided in the owner's review of 2026-12-09 (`openspec/config.yaml`, "Credit spending").
- **Sample preview redirects.** The sample stream is checked against the plugin's allowlist at its first address only. A redirect is followed by the audio player without a second check. No credentials are sent on that path. Accepted by the owner on 2026-12-22; no fix is planned.
- **Cancel during hand-off keeps the book.** Cancelling while the finished book is being added to the library does not undo the hand-off. Decided 2026-12-22.
- **Play while downloading.** A book that is still downloading does not keep its listening position. It starts at 0:00 and remembers its place once it is in the library. Accepted loss, 2026-12-22.
- **The pending checks are in memory.** A closed app stops them. The audit row stays `pending`, and the next open of the book checks again. Nothing is spent again.
- **A store's own repeat protection is outside Golpo.** Golpo never calls `acquire` twice for one confirmation. A store that charges twice for one call cannot be stopped by the app. The sheet's duplicate warning covers the next attempt after an uncertain outcome.
- **The audit is not in the library backup.** See "Backups". The operating system's backup may include it.

## For plugin authors

If you write an account plugin, read [plugins/guides/account.md](plugins/guides/account.md) for the `acquire` and `getDownload` contract, and [plugins/guides/security.md](plugins/guides/security.md) for the token and credit rules. The index of the plugin docs is [plugins/README.md](plugins/README.md).
