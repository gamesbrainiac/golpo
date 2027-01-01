# Design

## Decisions

### D1. The rows

The order and the groups, with the icon (Material, the outlined form where there is one) and the line under the name:

| Group | Row | Icon | State line (examples) |
| --- | --- | --- | --- |
| General | Appearance | `palette_outlined` | "Theme: System" |
| General | Playback | `play_circle_outline` | "Speed, skip buttons, sleep timer" |
| General | Notifications | `notifications_none` | "4 of 4 on", "Off in the system settings" |
| Text and summaries | Finding your place | `hearing` | "On", "Off" |
| Text and summaries | AI summaries | `auto_awesome_outlined` | the name of the source in use and its model, "Not set up" |
| Text and summaries | Unlinked texts | `menu_book_outlined` | "2 texts", "None" |
| Getting books | Downloads | `download_outlined` | "Over Wi-Fi only", "Also over mobile data" |
| Getting books | Watched folder | `folder_outlined` | the folder's name, "No folder chosen", "Golpo can no longer open it" |
| Getting books | Plugins | `extension_outlined` | "3 installed" |
| Your data | Backup | `save_outlined` | "Export or import your library" |
| Your data | Search history | `history` | "On this device only" |
| Your data | Acquisition history | `receipt_long_outlined` | "What plugins got for you" |
| Your data | About | `info_outline` | "Version 1.0.0" |

A row that a platform or an edition does not have today is left out, and an empty group with it. The words above are a proposal; where the app already has a word for a state, that word is used.

### D2. The state line

It reads the same state as the page and changes with it at once. While the state loads, or when it cannot be read, the line is left out and the row still opens its page. A state that needs the listener (the watched folder cannot be opened, notifications blocked by the system) is said in the line, in the colour of a problem and in words. The line never shows a key, a token or an address.

### D3. Look

Mockup B: a small heading per group; the rows of a group on one card with rounded corners and thin lines between them; the icon in the accent colour on a round, tinted ground 38 wide; a chevron at the end. Colours from the palette only, in light and dark. Rows are at least 56 high and grow with the text size; nothing is cut at 200 %.

### D4. Pages and routes

Each page is a route under `/settings`, with the back button and heading every settings page has. Links from other places in the app to a section (for example "Open AI summaries") open its page directly, and back leads to the overview.

### D5. Wide windows

From the width at which the shell shows its rail and the list still leaves the page at least 480, list and page stand side by side, the list about 400 wide. The row of the open page is marked, also for a screen reader. Without a choice Appearance is open. Going back leaves Settings, not the page. Turning the device or resizing the window keeps the open page.

### D6. Screen readers

A row is one button: name, then state ("Downloads, over Wi-Fi only"). Group headings are headings. The icons are decoration.

### D7. Input that is not saved

One question for every page: "Leave without saving?", with "Keep editing" as the filled button and "Leave without saving" beside it. Going back or a tap outside the question means "Keep editing". It names no value that was typed.

A page puts its fields into `UnsavedInput`, which knows whether something is unsaved and how to drop it. That is all a page does; the rest is in the shell:

- Going back is held as with any page that blocks Back. The gestures do not pull the page away: Android's back gesture and the swipe from the edge on iOS end in the question.
- Everything that changes the location (a row, a tab, a link, a notification) goes through the router, and the route of the page asks before it is left. After "Leave without saving" the router goes on to where it was asked to go. When a second way out comes while the question is open, the newest counts.
- Another tab asks as well, although the tabs keep their pages: typed text, possibly a token, would otherwise stay in a page nobody sees, and a link into Settings from another tab would drop it there without a word.
- The player opens over the page and keeps it, so it does not ask. Nor does a new window size.

An emptied field is nothing typed. A typed token always counts as unsaved, for a saved one is never read back to compare.
