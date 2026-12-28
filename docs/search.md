# Search

The Search tab searches the library and every plugin that can search, in one field. This
page describes how the pieces fit. The requirements are in
`openspec/changes/add-search-and-downloads/specs/unified-search/spec.md`; the behaviour is
checked by the scenarios in `features/unified-search/`.

## Sources

Every query goes to the same kinds of source. Each one is a `SourceSearcher`
(`packages/golpo_core/lib/src/search/source_searcher.dart`):

- `search(query, cancel)` returns a `SourceResults`: the rows and an optional `nextPage` token.
- `PagedSourceSearcher` adds `searchPage(query, page, cancel)` for sources that can load more.
  The coordinator pages only sources of that type.
- A source reports a problem by throwing `SearchSourceFailure` with a `SourceStatus`
  (rate limited, needs sign-in, offline, timed out, invalid response or failed).

The sources are:

- **Library** (`packages/golpo_core/lib/src/search/library_search_source.dart`): the library's own search, with the same folding
  and ranking as the library screen. Up to `librarySearchLimit` (50) books. It never goes
  offline.
- **Plugin** (`packages/golpo_core/lib/src/search/plugin_search_source.dart`, `packages/golpo_core/lib/src/search/plugin_search_port.dart`): a plugin with the
  `search` capability, called through the plugin host. A page keeps at most `searchPageLimit`
  (50) distinct items. A rate-limited answer blocks further calls to that plugin until the
  wait is over (the hint is clamped to 1 to 3600 seconds; 60 when the plugin gives none).
- **Text** (`packages/golpo_core/lib/src/search/text_search_source.dart`): a plugin with the `texts` capability (free texts).
  A text result never opens the audiobook detail screen.

A plugin with both capabilities has two sections: its audiobook section keeps the plugin id,
and its text section uses `SearchSource.textSourceIdOf(pluginId)`. Both follow the plugin's one
"Include in search" choice.

The app wires these in `app/lib/features/search/search_providers.dart`. The coordinator
reads the installed plugins and the preferences when a query is issued and when its plugins
are asked, so enabling, disabling or excluding a plugin applies to the next query.

The plugin host validates every plugin answer before the search sees it (invalid items and
repeated ids are dropped; `ContractLimits` in
`packages/golpo_core/lib/src/plugins/contracts/contract_limits.dart` sets the caps). Cover
images are never fetched by the UI; the host downloads them under the plugin's own allowlist
(`app/lib/features/search/search_covers.dart`).

## Query flow

`QueryController` (`packages/golpo_core/lib/src/search/query_controller.dart`) turns keystrokes into queries:

- The query is normalised first (`packages/golpo_core/lib/src/search/query_normalizer.dart`): trimmed, internal whitespace
  collapsed, at most `maxQueryLength` (200) characters.
- A query needs at least `minQueryLength` (2) characters. Below that, nothing runs, the
  previous query is cancelled and the screen shows recent searches.
- Plugins call web services, so they are asked less often than the library. The library is
  searched `libraryQueryDelay` (300 ms) after the last change. Plugins are asked
  `pluginQueryDelay` (2 seconds) after it, and only when the query has at least
  `minPluginQueryLetters` (3) letters. Letters are counted as a person sees them: no spaces,
  and an accent does not count on its own.
- Submitting with the keyboard action, "Search now", a recent search or a finished sign-in
  asks at once, with any length the query may have. The wait then ends, so nothing is asked
  twice.
- Both moments belong to one query with one `generation`. The library's section stays as it
  is when the plugins are asked.
- Each issued query gets a higher `generation` and a `CancelToken`. A new query, or a clear,
  cancels the previous one.

`SearchCoordinator` (`packages/golpo_core/lib/src/search/search_coordinator.dart`) runs the query:

- `onQuery` starts the library and shows remembered answers; `askPlugins` starts the plugins.
  Until then their sections are `idle`. Sections are fixed in one order when the query is
  issued: the library first, then plugin sources, then text sources, each in the user's plugin
  order. Answers only replace a section's state; they never reorder sections.
- Each answer is shown as soon as it arrives (incremental arrival).
- Each source call has its own token. It is cancelled when the call is superseded, when it
  runs past `searchSourceDeadline` (15 seconds; the section then shows "Taking too long"), or
  when the coordinator is disposed. Anything a source answers after that is dropped, and so is
  any answer for an older generation.
- Paging: "Show more" loads the next page with the token of that section only. Paging ends on
  an empty page, a repeated token, a token over `pageTokenMaxLength` (512 characters) or
  `searchSectionItemLimit` (1000 rows in one section). These are judgement calls; the design
  sets no limit.
- "Try again" repeats one source and always asks it. It is ignored while that source is still
  running.
- Submitting the query that is already shown asks only the sources without an answer to show:
  those that failed, are new, or are no longer remembered.

The results are one section per source, in that fixed order. Filter chips (`app/lib/features/search/search_filters.dart`)
pick one section to show; every source is still queried.

## Remembered answers and refresh

`SearchMemory` (`packages/golpo_core/lib/src/search/search_memory.dart`) keeps the finished
answers of plugins in memory. The same query to the same source and plugin version is shown
again without a call, with every page that was loaded. The app has one memory for the Search
tab and the Link a text screen (`app/lib/features/search/search_memory_provider.dart`).

- An answer is kept for `searchMemoryAge` (10 minutes) from its first page. The least recently
  used answers go first when there are more than 40 sections or 2,000 rows.
- Errors, time-outs, rate limits and cancelled answers are not kept.
- The answers of a plugin are dropped when it is updated, removed, turned off or paused, and
  when its account, its balance or a setting changes. An answer that was on its way during the
  change is shown but not kept. Memory pressure drops everything.
- Nothing is written to disk or to a log.
- The hints that compare with the library are worked out again each time. An availability badge
  can be up to 10 minutes old. It decides nothing: the detail screen reads the details again.
- Offline, plugin sections show "Offline" and not a remembered answer.
- A page token can be too old for the store. The section then shows "Could not load more", and
  "Try again" starts at the first page. The rows stay until the new answer arrives.

A refresh asks every source again, and each plugin once: pull the results down, press "Refresh
results" next to the title, or press Ctrl+R, Command+R or F5
(`app/lib/features/search/search_refresh.dart`). The rows of the library stay in place.

## Offline and sign-in

`SearchConnectivity` (`packages/golpo_core/lib/src/search/search_connectivity.dart`) is the interface the coordinator reads:
`isOnline` and a `changes` stream. A coordinator built without one is always online.

Nothing supplies real connectivity yet. `searchConnectivityProvider` returns
`AlwaysOnlineConnectivity`, so the offline states are reached only in tests (through a fake).
A later task must provide the real implementation.

When a query runs offline:

- Only the library is searched. The state has `offline` set, and the screen shows the offline
  banner ("You are offline. Showing your library only.").
- Network sections show "Offline". When connectivity returns, the coordinator drops the
  banner and queries those sections again, without user action.

A plugin that needs an account reports `needsSignIn`. Its section shows "Sign in to search"
with one control, which starts the plugin's sign-in through the account launcher. When the
sign-in succeeds, the section searches again.

## Recent searches and history

`SearchHistoryStore` (`packages/golpo_core/lib/src/search/search_history.dart`) keeps the normalised query text and when it was
last run. It keeps nothing else: no plugin, no result, no count. The Drift store uses the
`recent_searches` table on the library database. History stays on the device and is left out
of the library backup.

- A query is recorded when the user runs it (keyboard action or a recent entry), if it passes
  the two-character floor.
- A repeat replaces the older entry and moves to the top. Case and whitespace are folded for
  matching; diacritics are not.
- At most `maxRecentSearches` (10) entries are kept; the oldest is dropped.

There is no on/off switch for saving history. The store has a switch internally, but no
screen exposes it (owner decision, 2026-12-21). The only control is "Clear search history" in
Settings (`app/lib/features/settings/search_history_section.dart`). It asks for confirmation
and removes every entry.

The Search tab shows recent searches when the field holds fewer than the minimum characters.
Tapping an entry runs it again. Each entry can be removed, and the list can be cleared after
confirmation.

## "Include in search"

`SearchPreferences` (`packages/golpo_core/lib/src/search/search_preferences.dart`) holds one choice per plugin, stored in the
settings store. Plugins are included by default. Only the "off" choices are stored, under the
key `search.include.<pluginId>`, and `forgetPlugin` drops a removed plugin's choice.

Two screens change the same preference:

- The sources sheet (`app/lib/features/search/search_sources_sheet.dart`), opened from the tune button on the Search
  tab. It lists every enabled plugin with the search or texts capability, its domains, and an
  "Include in search" switch. It also shows the privacy note: the query text goes to the
  domains each included plugin declares.
- The plugin detail screen (`app/lib/features/plugins/detail/plugin_include_in_search.dart`),
  for plugins with the search or texts capability.

A change applies to the next query. Both screens reload the shared preference, so they agree.

## What the screen shows

`app/lib/features/search/search_screen.dart` renders the coordinator's state:

- **Nothing typed**: the recent searches, or the initial explanation when there are none.
- **Below the minimum length**: recent searches, as above.
- **Before the library was searched**: still the recent searches or the explanation.
- **Plugins wait**: the library's section, then one line, "Plugins are searched when you stop
  typing" or, below 3 letters, "Plugins are searched by themselves from 3 letters on", with
  "Search now". Without a plugin that can search there is no such line.
- **Searching**: one section per source; a section shows "Searching" until its answer arrives.
- **Results**: rows with cover or placeholder, title, authors, source name, optional narrators
  and duration, an availability badge and a duplicate hint ("Possibly in your library").
  Each section has a header with its count ("Mock Store, 20 results") and "Show more" when
  there is another page.
- **Empty section**: "No matches".
- **Every source finished empty**: "No results for <query>", with "Check the spelling" and an
  "Add a plugin" action that opens the plugin list.
- **Section problems**: "Could not be searched", "Taking too long", "Returned results Golpo
  could not read", "Try again in ..." for a rate limit (its control turns on when the wait is
  over), and "Could not load more" after a failed page. Each has its own control.
- **Library only, no plugin**: a note links to the plugin list ("Add a plugin to search
  catalogues").

The words are in `packages/golpo_core/lib/src/search/search_strings.dart` (domain) and
`app/lib/features/search/search_text.dart` (screen).

## Accessibility

- Each result row is one spoken label: title, authors, source, badge and duplicate hint. Its
  plain text is never parsed or linked, and long text is truncated with an ellipsis.
- The field's clear control and the sources button have tooltips and a 44 by 44 minimum
  target. Recent-search entries have a spoken "Recent search <query>" label.
- "Refresh results" does for a keyboard or a screen reader what pulling down does.
- The filter chips scroll sideways, so nothing clips at large text sizes.
- Four things are spoken, each once per change (`app/lib/features/search/search_announcements.dart`): a plugin
  section arrived with results; a plugin section failed; the query ran offline; a rate-limit
  wait ended. The library section and the line about waiting plugins are never announced. A
  refresh is a change, so its results are spoken once more.
- The offline banner and the section messages are text, never colour alone.

## Limits

| Limit | Value | Where |
| --- | --- | --- |
| Query length | 200 characters | `packages/golpo_core/lib/src/search/query_normalizer.dart` |
| Minimum query | 2 characters | `packages/golpo_core/lib/src/search/query_normalizer.dart` |
| Letters before plugins are asked by themselves | 3 | `packages/golpo_core/lib/src/search/query_normalizer.dart` |
| Wait for the library | 300 ms | `packages/golpo_core/lib/src/search/query_controller.dart` |
| Wait for plugins | 2 s | `packages/golpo_core/lib/src/search/query_controller.dart` |
| Remembered answers | 10 minutes, 40 sections, 2,000 rows | `packages/golpo_core/lib/src/search/search_memory.dart` |
| Source deadline | 15 s | `packages/golpo_core/lib/src/search/search_coordinator.dart` |
| Rows per section | 1000 | `packages/golpo_core/lib/src/search/search_coordinator.dart` |
| Library rows per query | 50 | `packages/golpo_core/lib/src/search/library_search_source.dart` |
| Plugin rows per page | 50 | `packages/golpo_core/lib/src/search/plugin_search_source.dart` |
| Items scanned per plugin page | 100 | `packages/golpo_core/lib/src/plugins/contracts/contract_limits.dart` |
| Text items per page | 100 | `packages/golpo_core/lib/src/plugins/contracts/contract_limits.dart` |
| Page token length | 512 | `packages/golpo_core/lib/src/plugins/contracts/contract_limits.dart` |
| Rate-limit back-off | 1 to 3600 s (default 60 s) | `packages/golpo_core/lib/src/search/plugin_search_source.dart` |
| Recent searches | 10 | `packages/golpo_core/lib/src/search/search_history.dart` |
| Covers kept in memory | 100 | `app/lib/features/search/search_covers.dart` |

## Tests and features

- Feature files (the spec in Gherkin): `features/unified-search/`. Layers are tagged
  `@domain`, `@widget` and `@tooling`.
- Domain steps: `packages/golpo_core/test/steps/unified_search_steps.dart`, with unit tests in
  `packages/golpo_core/test/search/`.
- Widget steps and generated tests: `app/test/steps/` and `app/test/bdd/features/unified-search/`
  (generated from the feature files by `tools/bdd/sync-features.sh`).
- Widget and screen tests: `app/test/features/search/`, `app/test/features/settings/clear_search_history_test.dart`
  and `app/test/features/plugins/include_in_search_test.dart`.
- Run everything with `make bdd`; the trace check (`make trace`) requires every spec scenario
  to have a feature scenario, since `add-search-and-downloads:unified-search` is listed in
  `tools/trace/in-progress.txt`.
