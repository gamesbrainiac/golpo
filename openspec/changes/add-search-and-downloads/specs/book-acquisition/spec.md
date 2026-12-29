# Spec Delta

## Purpose

Defines the book detail screen for plugin results and the host-controlled path from "I want this" to an owned book on the device, ensuring no credit is ever spent without an explicit, host-rendered confirmation and that every attempt is recorded.

## ADDED Requirements

### Requirement: Book detail content
Opening a plugin result SHALL show a detail screen with cover, title, authors, narrators, length, chapter count and list, download size (`sizeBytes`), the plugin name, the account's credit balance when the plugin has an account, the primary action, a sample control when available, and the description. Fields the plugin does not supply SHALL be omitted without gaps.

#### Scenario: Full detail
- **WHEN** a credit-cost title opens and `getDetails` returns description, chapters and a 12 hour length
- **THEN** the screen shows cover, title, author, narrator, "12 h", chapters, description and the primary action

#### Scenario: Optional fields absent
- **WHEN** details have no narrator, chapters or description
- **THEN** those areas are not rendered and layout has no empty headings

#### Scenario: Chapters are bounded
- **WHEN** details list 400 chapters
- **THEN** the screen shows the first 10 with "Show all chapters" and displays titles as plain text

#### Scenario: Large text
- **WHEN** the text scale is 200% on a 320 pt wide device
- **THEN** all content reflows without clipping and actions remain reachable by scrolling

### Requirement: Details loading and failure
The screen SHALL show cover, title and authors from the search result immediately, then load details with `getDetails`, showing a loading state for the remainder. Failures SHALL be mapped by error code with a retry, and a `not-found` outcome SHALL show "This title is no longer available" with no acquisition actions.

#### Scenario: Instant header
- **WHEN** the user taps a search result
- **THEN** title and authors are visible before `getDetails` resolves

#### Scenario: Title removed from the store
- **WHEN** `getDetails` rejects with `not-entitled` reason `not-found`
- **THEN** the screen shows "This title is no longer available" and offers no acquisition action

#### Scenario: Network failure offers retry
- **WHEN** `getDetails` rejects with `network`
- **THEN** the screen shows an attributed error with "Try again" and keeps the header

#### Scenario: Offline
- **WHEN** the device is offline
- **THEN** the screen shows the header from the result, says "Connect to see details and get this book", and offers no acquisition action

### Requirement: A store that asks to wait is said so
When a store or plugin answers "too many requests" with a waiting time, before or during a spend, the screen SHALL say how long to wait ("Try again in 40 seconds"; minutes for a long wait), and "Try again" SHALL be off until then, because Golpo itself refuses the request during that time. The waiting time comes from a plugin or a store and SHALL be treated as untrusted: a missing, zero, negative or absurdly long (over an hour) one leaves the text as it was and "Try again" on. The wait SHALL be announced once to screen readers, not every second. "Try again" SHALL ask for a new confirmation as always: nothing about when credits are spent, or when an approval is made, used up or thrown away, changes.

#### Scenario: A refused spend with a waiting time
- **WHEN** `acquire` rejects with `rate-limited` and asks to wait 40 seconds
- **THEN** the screen shows "The plugin is busy. Try again in a moment." and "Try again in 40 seconds", "Try again" is off until the 40 seconds have passed, and no request is sent meanwhile

#### Scenario: Try again after the wait asks anew
- **WHEN** the wait is over and the user taps "Try again"
- **THEN** a new confirmation is shown, and no earlier approval is used again

#### Scenario: A waiting time that cannot be believed
- **WHEN** `acquire` rejects with `rate-limited` and asks to wait 99999999 seconds
- **THEN** the screen shows "The plugin is busy. Try again in a moment." with "Try again" on and says nothing about a waiting time

### Requirement: Primary action selection
The primary action SHALL be chosen by the host from verified facts: "Play" when the book is in the library; "Download" when the title is free or the plugin reports it owned; "Use 1 credit" (naming the count) when credits can pay and the balance covers them; otherwise an explanation such as "You have 0 credits"; otherwise "Sign in". Money purchase actions and prices are never shown. The action SHALL be derived from `getDetails` and `getAccount`, never from the search badge alone.

#### Scenario: In library
- **WHEN** the book is already in the library by recorded source
- **THEN** the primary action is "Play" and no download or acquisition action is shown

#### Scenario: Owned title downloads
- **WHEN** the account reports the title owned
- **THEN** the primary action is "Download"

#### Scenario: Credit title with enough credits
- **WHEN** details list `credit` and the balance is 3
- **THEN** the primary action reads "Use 1 credit"

#### Scenario: Search badge cannot grant ownership
- **WHEN** the search item said `owned` but `getDownload` rejects with `not-entitled`
- **THEN** the screen shows the details-based acquisition options and never records a purchase

### Requirement: No money purchase actions
The screen SHALL NOT show prices or money purchase actions. When a title cannot be paid for with credits, the screen SHALL explain why (for example "You have 0 credits") and offer no purchase route. Plugin-supplied prices or `purchase` methods SHALL be ignored.

#### Scenario: No credits
- **WHEN** the account has no credits and details list `credit`
- **THEN** the screen shows "You have 0 credits" with no spend action and no price

#### Scenario: Purchase method ignored
- **WHEN** `acquireMethods` lists `purchase` or details include a price
- **THEN** no purchase action or price is shown

#### Scenario: Accessible actions
- **WHEN** a screen reader focuses each action
- **THEN** labels state the exact credit cost and targets are at least 44 pt

### Requirement: Account and credit balance display
For a plugin with the account capability the screen SHALL show the account state from `getAccount`: signed out with "Sign in", or the display name and credit balance with the time last updated. The balance SHALL be refreshed when the screen opens, and a stale or unavailable balance SHALL be labelled as such.

#### Scenario: Balance shown
- **WHEN** `getAccount` returns a balance of 2
- **THEN** the screen shows "2 credits" and the time it was updated

#### Scenario: Balance unavailable
- **WHEN** `getAccount` fails with `network`
- **THEN** the last known balance is shown labelled "last updated yesterday" or "unknown" if none exists

#### Scenario: Signed out
- **WHEN** the plugin account is signed out
- **THEN** the screen shows "Sign in to Mock Store" instead of a balance and the credit action is not offered

#### Scenario: Plugin without account
- **WHEN** a free-only plugin has no account capability
- **THEN** no account or balance area is shown

### Requirement: Host-owned confirmation before spending
Before any `acquire` call the host SHALL show its own confirmation naming the title, the plugin and the exact cost taken from the most recent `getDetails`, and SHALL call `acquire` only after the user confirms. The confirmation SHALL be rendered entirely by the host and SHALL NOT include plugin-supplied markup.

#### Scenario: Confirmation names everything
- **WHEN** the user taps "Use 1 credit" for Dracula from Mock Store
- **THEN** the sheet reads "Use 1 credit for Dracula from Mock Store?" with Confirm and Cancel

#### Scenario: Cancel spends nothing
- **WHEN** the user cancels or dismisses the sheet
- **THEN** `acquire` is not called and the audit log records "cancelled"

#### Scenario: Stale details are refreshed
- **WHEN** the displayed details are older than 60 seconds at confirmation time
- **THEN** the host re-fetches `getDetails` and shows the confirmation with the refreshed cost

#### Scenario: Cost changed
- **WHEN** the refreshed cost differs from what the screen showed
- **THEN** the sheet shows the new cost with "Cost changed" and still requires confirmation

#### Scenario: Sheet is accessible
- **WHEN** a screen reader focuses the sheet
- **THEN** it announces title, plugin and cost, and Confirm and Cancel are at least 44 pt with labels that include the cost

### Requirement: Confirmation cannot be skipped
Every credit spend SHALL show the host confirmation sheet. There SHALL be no setting, in the app or in any plugin, and no one-tap mode that skips it.

#### Scenario: Sheet always shown
- **WHEN** the user taps "Use 1 credit"
- **THEN** the confirmation sheet is shown and `acquire` is not called until Confirm

#### Scenario: No skip setting exists
- **WHEN** the user opens any plugin's settings or the app settings
- **THEN** no option to skip or reduce spend confirmation is present

### Requirement: Single-use confirmation token
Every confirmation SHALL mint a fresh random single-use token passed as the `acquire` token parameter and consumed on first use. A retry after any failure SHALL require a new confirmation and a new token, and a token SHALL NOT be reusable for a different title, method or plugin.

#### Scenario: One token per call
- **WHEN** the user confirms
- **THEN** `acquire` is called exactly once with a token that was not used before

#### Scenario: Retry needs new confirmation
- **WHEN** `acquire` fails with `network` and the user taps "Try again"
- **THEN** the confirmation is shown again and a new token is used

#### Scenario: Token bound to the acquisition
- **WHEN** a token minted for title A is presented for title B
- **THEN** the host refuses the call and nothing is sent to the plugin

#### Scenario: Double tap
- **WHEN** the user double-taps Confirm
- **THEN** only one `acquire` call is made

### Requirement: Confirmation bound to the plugin version and the account
A confirmation SHALL be good only for the plugin version and the signed-in account its details and balance were read from. An update, a sign-in, a sign-out, a removal, a new install and switching the plugin off or on SHALL each void every earlier confirmation of that plugin, and so SHALL a session that ended and came back as another account. The host SHALL refuse the spend before the plugin is called, also one that was already queued, and SHALL record nothing as spent. A session the same account renews SHALL NOT void a confirmation; when the host cannot tell whether it is the same account it SHALL refuse. An open confirmation SHALL close with one plain sentence that gives the reason, and the details and the balance SHALL be read again before the user can confirm afresh.

#### Scenario: Plugin updated after the confirmation
- **WHEN** the plugin is updated between Confirm and the spend
- **THEN** the plugin receives no `acquire` call, the attempt is not recorded as spent and the user must confirm again

#### Scenario: Account changed after the confirmation
- **WHEN** another account signs in to the plugin between Confirm and the spend
- **THEN** the plugin receives no `acquire` call and the balance shown is read again

#### Scenario: Open confirmation closes when the plugin or its account changes
- **WHEN** the plugin is updated or its account changes while the confirmation is open
- **THEN** the confirmation closes, one sentence that is also announced gives the reason, and the details and balance are read again

### Requirement: Cost comes from details only
The cost and available methods used for any decision, label or confirmation SHALL come from `getDetails` for that title, and the search item availability SHALL be informational only. If details contradict the search badge, details SHALL win and the screen SHALL show the details-based options.

#### Scenario: Search says free, details say credit
- **WHEN** the search result said it was `free` and details return `acquireMethods: ['credit']`
- **THEN** the screen offers "Use 1 credit" and never starts an unconfirmed acquisition

#### Scenario: Zero or negative cost rejected
- **WHEN** details contain `credits: 0` or a negative credit count for method `credit`
- **THEN** the host treats details as invalid and shows an error, with no spend actions

#### Scenario: Unknown method ignored
- **WHEN** `acquireMethods` includes `"barter"` or `"purchase"`
- **THEN** the host ignores that method and shows only known ones

#### Scenario: Non-credit acquire method rejected
- **WHEN** a plugin or caller invokes `acquire` with a method other than `credit`
- **THEN** the host rejects it as a plugin fault and records nothing as spent

### Requirement: Entitlement and credit outcomes
The host SHALL map acquisition outcomes to host behaviour: `not-entitled` with reason `insufficient-credits` shows "Not enough credits" with no purchase route; reason `already-owned` or status `owned` leads to download after entitlement is verified; `not-found` shows "no longer available"; any other `not-entitled` shows a generic "You can't get this title with this account".

#### Scenario: Insufficient credits
- **WHEN** `acquire` rejects with `not-entitled` reason `insufficient-credits`
- **THEN** the screen shows "Not enough credits", refreshes the balance and offers no purchase

#### Scenario: Already owned
- **WHEN** `acquire` rejects with `not-entitled` reason `already-owned`
- **THEN** the host verifies with `getDownload`, then starts the download without a second spend

#### Scenario: Owned claim not verified
- **WHEN** `acquire` resolves `owned` but `getDownload` rejects `not-entitled`
- **THEN** the screen shows "The store did not confirm this title" and records the attempt as unverified

#### Scenario: Unknown reason
- **WHEN** a plugin rejects with `not-entitled` and a reason the host does not know
- **THEN** the generic message is shown with the reason text as plain text truncated to 200 characters

### Requirement: Sign-in hand-off
When `getDetails`, `getAccount`, `acquire` or `getDownload` rejects with `auth-required`, the screen SHALL show the plugin account as needing sign-in and offer "Sign in" that opens the plugin's sign-in flow. After a successful sign-in the screen SHALL refresh account and details and return the user to the same screen, and SHALL NOT repeat a spend automatically.

#### Scenario: Auth required during acquire
- **WHEN** `acquire` rejects with `auth-required`
- **THEN** the screen shows "Sign in to Mock Store to continue" and no spend is recorded as completed

#### Scenario: Sign-in returns to the title
- **WHEN** the user signs in successfully from this screen
- **THEN** the same title is shown with a refreshed balance and the user must tap the action again

#### Scenario: Sign-in cancelled
- **WHEN** the user cancels sign-in
- **THEN** the screen stays signed out with the "Sign in" action available and no error dialog

#### Scenario: Sign-in accessible
- **WHEN** a screen reader focuses the sign-in action
- **THEN** it reads "Sign in to Mock Store" with a 44 pt target

### Requirement: Pending acquisitions
When `acquire` resolves with status `pending` the host SHALL show "Waiting for Mock Store to confirm", check entitlement with `getDownload` at increasing intervals for up to 2 minutes, start the download once it is verified, and otherwise offer "Check again" without ever calling `acquire` again automatically.

#### Scenario: Pending then owned
- **WHEN** `acquire` returns `pending` and a later `getDownload` succeeds
- **THEN** the download starts and the attempt is recorded as completed

#### Scenario: Still pending after two minutes
- **WHEN** entitlement is still not confirmed after 2 minutes
- **THEN** the screen shows "Still waiting" with "Check again" and no new `acquire` is made

#### Scenario: Leave and return
- **WHEN** the user leaves the screen while pending
- **THEN** checking continues in the background and the Downloads tab shows the title as waiting for confirmation

### Requirement: Uncertain outcome after confirmation
If `acquire` fails with `network`, times out or the plugin faults after the user confirmed, the host SHALL record the attempt as outcome unknown, refresh `getAccount` and entitlement, and tell the user "We could not confirm whether this went through". The same SHALL hold when the host stops the call after the plugin was given it, because the plugin is removed, turned off or paused; a call stopped before that was never sent and SHALL be recorded as failed. An update SHALL wait for the answer of a running `acquire`, and that answer counts. A retry SHALL carry a warning and require a fresh confirmation.

#### Scenario: Timeout after confirm
- **WHEN** `acquire` exceeds its deadline
- **THEN** the attempt is recorded "unknown", the balance is refreshed and the message is shown

#### Scenario: Plugin removed or turned off during the spend
- **WHEN** the plugin is removed or turned off while its `acquire` runs
- **THEN** the attempt is recorded "unknown", the message is shown, and "Try again" carries the duplicate warning

#### Scenario: Balance shows a spend
- **WHEN** the refreshed balance is lower than before and `getDownload` succeeds
- **THEN** the host treats the title as owned and starts the download without another spend

#### Scenario: Retry warns of duplicate risk
- **WHEN** the user taps "Try again" after an unknown outcome
- **THEN** the confirmation sheet adds "You may already have been charged. Check your account first."

#### Scenario: Offline at confirm
- **WHEN** the device is offline when the user taps the action
- **THEN** no confirmation is shown, "You are offline" is shown, and nothing is recorded as an attempt

### Requirement: Automatic download after acquisition
After an acquisition is verified, the host SHALL call `getDownload`, validate the descriptor, and enqueue the download automatically, navigating nothing away from the detail screen but showing progress there and in the Downloads tab. Free and owned titles SHALL follow the same path from the "Download" action without a spend confirmation.

#### Scenario: Acquire then download
- **WHEN** a credit acquisition resolves `owned`
- **THEN** a download is enqueued with the validated descriptor and the screen shows "Added to downloads"

#### Scenario: Download start fails after acquisition
- **WHEN** `getDownload` rejects with `network` after a successful acquire
- **THEN** the screen shows "This book is available. Download will retry." with "Download now" and never asks to spend again

#### Scenario: Invalid descriptor
- **WHEN** the descriptor is rejected as `invalid-descriptor`
- **THEN** no download is enqueued, the error is attributed to the plugin and the attempt remains recorded as acquired

#### Scenario: Free title skips the sheet
- **WHEN** the user taps "Download" on a free title
- **THEN** no spend confirmation is shown and the download is enqueued

### Requirement: Sample playback
When details include an HTTPS `sampleUrl` on the plugin's allowlist, the screen SHALL offer "Play sample", played by the host through a preview player that does not touch library, progress or the book queue. Starting a sample SHALL pause book playback, and leaving the screen SHALL stop the sample.

#### Scenario: Sample plays
- **WHEN** the user taps "Play sample"
- **THEN** the sample streams with play and pause controls and the current book is paused

#### Scenario: Off-allowlist sample hidden
- **WHEN** the sample URL is on an undeclared domain
- **THEN** no sample control is shown

#### Scenario: Sample failure
- **WHEN** the sample cannot load
- **THEN** the control shows "Sample unavailable" and the rest of the screen is unaffected

#### Scenario: Sample is accessible
- **WHEN** a screen reader focuses the sample control
- **THEN** it reads "Play sample of Dracula" or "Pause sample" with a 44 pt target

### Requirement: Acquisition audit record
The host SHALL record every acquisition attempt, including cancelled confirmations, with time, plugin, title id and name, method, displayed cost, confirmation kind (always sheet), outcome (cancelled, completed, pending, failed, unknown, unverified) and error code, and SHALL show this history in the plugin's detail screen. Records SHALL contain no tokens or credentials and SHALL survive plugin removal.

#### Scenario: Completed attempt recorded
- **WHEN** a credit acquisition completes
- **THEN** a record shows time, "Dracula", "1 credit", "Sheet", "Completed"

#### Scenario: Failed attempt recorded
- **WHEN** `acquire` fails with `not-entitled`
- **THEN** a record with outcome "Failed" and the code is stored

#### Scenario: No secrets stored
- **WHEN** records are exported or logged
- **THEN** they contain no confirmation token, cookie or secure-storage value

#### Scenario: History survives plugin removal
- **WHEN** the plugin is removed
- **THEN** its acquisition records remain readable under Settings

#### Scenario: Acquisition history is cleared
- **WHEN** the user taps "Clear acquisition history" on the acquisition history screen and confirms
- **THEN** every resolved record (completed, failed, cancelled) of every plugin is removed, unfinished records (pending, unknown, unverified) stay with a note, and the cleared history stays cleared after an app restart

#### Scenario: History is readable by assistive tech
- **WHEN** a screen reader reads a record
- **THEN** it reads one sentence such as "5 March, Dracula, 1 credit, completed"

### Requirement: Detail screen accessibility and layout
The detail screen SHALL be navigable in reading order (title, people, facts, actions, description), SHALL label the cover with the title, SHALL keep primary actions reachable at 200% text and on 320 pt widths, and SHALL announce state changes such as "Added to downloads" politely.

#### Scenario: Reading order
- **WHEN** a screen reader traverses the screen
- **THEN** it reads title, authors, narrator, length, size, balance, actions, description in that order

#### Scenario: State change announced
- **WHEN** a download is enqueued from the screen
- **THEN** a polite announcement "Added to downloads" is made without moving focus

#### Scenario: Sticky action reachable
- **WHEN** the description is long at 200% text
- **THEN** the primary action remains reachable without scrolling to the end
