# LibriVox debrid device checklist

An owner-run check of the LibriVox download routes through TorBox and Premiumize. It needs the tablet, and it needs your own provider accounts. The lead helps over adb. Nothing here is automatic: you do each step and write what you saw.

The checks come from design D14 of the change `add-librivox-debrid`. The plugin is LibriVox version 0.2.2.

## Before you start

- Device: the Samsung Galaxy Tab S8, with the app installed from the current build.
- Accounts: a TorBox account with a plan, and a Premiumize account with a plan. Have each API key ready where you can copy it. Keep each key on the tablet or in your password manager. **Never paste a key into a chat, a ticket, this file or a message to the lead.** This page uses `TEST-KEY` as the example everywhere.
- Books:
  - "Beacon Second Reader" (LibriVox, 68 chapters). It is probably **not** cached at a provider, so it needs the wait.
  - One popular LibriVox title that is likely cached already. Pick it before you start.
- A stable Wi-Fi connection, and about 1 GB free on the tablet.
- A pen or the notes app. Each step has a line for the result: write "pass" or "fail" and what you saw.

## What the route does, in short

LibriVox can download from archive.org (the default, called "LibriVox (archive.org)") or through TorBox or Premiumize. With a provider route, the provider fetches the whole recording first. That is about six times what you download, so an uncached book can take 10 to 25 minutes. The app shows "Preparing download" and asks again by itself, for up to 30 minutes.

## Limits you should know about

These are accepted, so they are not failures:

- **No silent fallback.** If a provider download fails, the app offers "Try again" and "Plugin settings". It never switches to archive.org by itself.
- **Size-only check.** The app checks the size of every file. It does not check the content. A provider that served other bytes of the same length would not be noticed.
- **A TorBox link carries your key.** TorBox download links hold your API key. The key goes only to TorBox's own hosts, and it is never logged or backed up.
- **Five TorBox regions.** The plugin accepts TorBox download servers in `weur`, `neur`, `ceur`, `nord` and `seur` only. A download from any other region is refused. The plugin log then names the host (the name only), and the download shows "LibriVox could not prepare this download. Its activity log says why."
- **A restart gap.** If you change the route in the middle of a download and then restart the app, a partly downloaded file may carry on from the earlier source's bytes. Changing the route without a restart starts the file again from zero (step 14).
- **Removing a key does not stop a running download.** The download that already runs keeps using the key until it ends or you cancel it.

## The steps

### A. The settings screen

1. **Fresh install.** Open Plugins, then LibriVox. Scroll to the settings.
   - Expect three rows: "Download from" (shows "LibriVox (archive.org)"), "TorBox API key" and "Premiumize API key". Both key rows say "Not set".
   - Result: ______________________

2. **Enter the TorBox key.** Tap "TorBox API key". A sheet opens.
   - Expect: the field is empty and masked (dots). Paste works. The sheet says the key is stored in the device's keychain.
   - Expect: the Samsung keyboard shows no offer to learn or save the word. No password manager offers to save it.
   - Paste your TorBox key and tap Save.
   - Result: ______________________

3. **After saving.** Look at the row.
   - Expect: it says "Set". The key is shown nowhere. Open the sheet again: the field is empty, and the sheet says the saved key is never shown.
   - Result: ______________________

4. **Enter the Premiumize key** the same way (steps 2 and 3).
   - Result: ______________________

### B. A TorBox download

5. **Cached title.** Set "Download from" to TorBox. Open the title you picked as likely cached. Tap Download.
   - Expect: "Added to downloads" after a short wait (a few seconds to a minute). "Preparing download" may flash first.
   - Result: ______________________

6. **Uncached title.** Open "Beacon Second Reader". Tap Download.
   - Expect: "Preparing download" with a Cancel button. The app asks again by itself. This can take about 22 minutes on TorBox. Then "Added to downloads".
   - You may skip the wait: write "skipped" and the minute you stopped. Tap Cancel. The provider keeps working, so a later "Try again" or Download finds the book ready.
   - If it takes more than 30 minutes, expect "This is taking longer than usual" with "Try again" and "Plugin settings". That is also a valid result.
   - Result: ______________________

7. **The download finishes.** Open Downloads.
   - Expect: 68 files. The download completes with no failure, and the book plays from the library.
   - Expect: the file sizes match the direct route. (The lead compares them with the archive's list over adb.)
   - Result: ______________________

### C. A Premiumize download

8. **Cached title.** Set "Download from" to Premiumize. Download the likely cached title.
   - Expect: "Added to downloads" soon, then the book completes and plays.
   - Result: ______________________

9. **Uncached title.** Download "Beacon Second Reader" through Premiumize, or another book that is not cached. A different book than TorBox's gives a clean test.
   - Expect: "Preparing download", about 11 minutes, then "Added to downloads". You may skip the wait as in step 6.
   - Result: ______________________

### D. Wrong key, missing key, and a route change

10. **A wrong key.** Remove the TorBox key (step 15's way), then enter `TEST-KEY` as the TorBox key. Keep the route on TorBox. Tap Download on a new book.
    - Expect: "Check this plugin's settings" with a "Plugin settings" button only. No "Try again" and no "Sign in".
    - Tap "Plugin settings": the LibriVox screen opens.
    - Result: ______________________

11. **A route with no key.** Remove the key of the chosen route and keep that route. Tap Download.
    - Expect: the same "Check this plugin's settings" text and "Plugin settings" button. No request goes to the provider.
    - Result: ______________________

12. **Back to archive.org.** In "Plugin settings", set "Download from" to "LibriVox (archive.org)". Tap Download again.
    - Expect: the direct download starts. This is two taps by design.
    - Result: ______________________

13. **Put the TorBox key back** before step 14 (enter your real key).
    - Result: ______________________

14. **Changing the route in the middle of a download.** Start a TorBox download of a long book that is cached or ready. While a file is about halfway, open Plugin settings and change "Download from" to Premiumize or to archive.org. Do **not** restart the app. Return to Downloads.
    - Expect: the file that was in progress starts again from zero when the app asks for a new link on another provider's domain. Finished files stay. Nothing is stitched from two servers.
    - Result: ______________________

### E. Removing keys and the plugin

15. **Remove a key.** Open the sheet of a key that is "Set", then tap Remove.
    - Expect: a confirmation "Remove <name>?" that says "Downloads in progress keep using this key until they finish or are cancelled." After you confirm, the row says "Not set".
    - Result: ______________________

16. **Remove the plugin.** Enter a key again and note that it says "Set". Remove the LibriVox plugin (its screen, "Remove plugin"). Then in the plugin list tap "Restore built-in plugins" and open LibriVox.
    - Expect: both key rows say "Not set". The keys are gone from the device.
    - Result: ______________________

### F. No key in any file

The app must never write your key into a log or a backup. You check this on the tablet only. **Never paste a key or the exported file anywhere else.** Search for the first six characters of the key, not the whole key. A real key has at least six characters. For example, a key `TEST-KEY` would be searched as `TEST-K`.

17. **The plugin log.** Start a TorBox download (a cached title is quick). Open Plugins, then LibriVox, then its log, and tap "Export log". Open the saved file on the tablet in a text app and use its find tool (or ask the lead to run `grep` with the first six characters on the device).
    - Do this for the TorBox key and for the Premiumize key.
    - Expect: no match for either. A key in a log would show as `[redacted]`, not as the text.
    - Result: ______________________

18. **A library backup.** In Settings, Backup, tap "Export library data". Save the file on the tablet and search it the same way.
    - Expect: no match for either key.
    - Result: ______________________

19. **The transfer log.** With the tablet on USB, the lead runs `adb logcat -s GolpoTransfer` during a TorBox download and searches the output for the same six characters.
    - Expect: no match. The log has host names and ids only.
    - Result: ______________________

### G. Offline during "Preparing"

20. **Airplane mode.** Start a download of an uncached book and wait for "Preparing download". Turn on airplane mode for about a minute, then turn it off. Tap Download again.
    - Expect: an offline message while it is off, and no crash. When you are back online and download again, the provider's dashboard (TorBox or Premiumize) shows **one** item for the book, not two.
    - Result: ______________________

### H. An unlisted region (only if it happens)

21. **A refused TorBox host.** If a TorBox download is refused with "LibriVox could not prepare this download. Its activity log says why.", open the plugin log.
    - Expect: an entry that names a download server. Write the server's host name here, and tell the lead. Do not copy the whole log. The plugin needs an update to add that region.
    - Result: ______________________

## When you finish

- Remove `TEST-KEY` from any key row you used it in, and delete the exported log and backup files from the tablet.
- Send the lead the filled-in results, and tell the lead the app version. Do not send a key or an exported file.
- If a step fails, write what was on the screen and the minute it happened. The lead can read the rest from the plugin log and `adb logcat`.
