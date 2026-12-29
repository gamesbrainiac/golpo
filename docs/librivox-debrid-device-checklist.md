# LibriVox debrid device checklist

An owner-run check of the LibriVox download routes through TorBox and Premiumize. It needs the tablet, and it needs your own provider accounts. The lead helps over adb. Nothing here is automatic: you do each step and write what you saw.

The checks come from design D14 of the change `add-librivox-debrid`. The plugin is LibriVox version 0.2.10. Section I (steps 22 to 29) checks the preparing state of LibriVox 0.2.5 and app builds that have it.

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
- **A TorBox link carries your key.** TorBox download links hold your API key. The key goes to TorBox's API and to the server that a TorBox link names, and to no other. It is never logged or backed up.
- **LibriVox says "Can contact any website".** TorBox and Premiumize choose the download server, and nobody can list all of them. The plugin uses an unlisted server only for a link that one of them has just handed out. Searches, archive.org and the providers' own addresses stay on the plugin's short list.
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

16. **Remove the plugin.** Enter a key again and note that it says "Set". Remove the LibriVox plugin (its screen, "Remove plugin"). Then bring LibriVox back: in the open edition tap "Restore built-in plugins" in the plugin list; in the store edition install it again from "Plugins from Golpo" and accept its consent screen. Open LibriVox.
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

### H. The update to 0.2.10 and a download from any server

21. **Update an installed 0.2.7.** Use a tablet that has LibriVox 0.2.7 with "Download from" set to TorBox and the key "Set". Install the new app over the old one and open it. Open Plugins.
    - Expect: no sheet opens by itself. The LibriVox row says "Update available". Its screen has a card "Updates" with "Version 0.2.10 is available" and an Update button.
    - Tap Update. Expect the title "Update LibriVox to 0.2.10?", then "New access" and "New: can contact any website" with an explanation that names the keys. Tap Cancel first: nothing changes, and the update is still offered. Then tap Update again and approve.
    - Expect: "Updated LibriVox to 0.2.10". "Download from" still says TorBox, and the key row still says "Set".
    - Result: ______________________

21a. **A small download through each provider.** Use a short LibriVox recording (the whole item under 200 MB) with TorBox, then another one with Premiumize.
    - Expect: both finish. The lead reads the server names from `adb logcat -s GolpoTransfer`. A server outside `tb-cdn.st` and `energycdn.com` is now fine. Write only the server name here.
    - If the app says "TorBox returned a link that is not usable" in the plugin log, tell the lead. Do not copy the link.
    - Result: ______________________

### I. The preparing state in Downloads (LibriVox 0.2.6, host API 1.2)

**None of steps 22 to 29 has been run on a device.** They are written from the design and the tests, and the result lines are empty. Each step that sends an uncached book creates **one transfer in your TorBox or Premiumize account. The app never deletes it.** Remove those transfers in the provider's dashboard when you finish. Use "Beacon Second Reader" or another book that is not cached. These steps need your real key, so keep it on the tablet.

22. **Sent to the provider, with progress.** Set "Download from" to TorBox. Tap Download on an uncached book. Open the Downloads tab. Then repeat with Premiumize and another uncached book.
    - Expect: within about a minute a row in Downloads says "Preparing download" with a line "Sent to TorBox. Preparing: <n>%" (or "Sent to Premiumize. ..."). Before the provider reports a fraction the line says "Waiting in its queue." or "Waiting for it to prepare the files.", and near the end "Almost ready.". There is a progress bar and "Waiting less than a minute", later "Waiting <m> min". The percent never reads 100 while it prepares.
    - Expect: the book screen shows the same lines. TalkBack reads the row as one sentence with the percent, then Cancel.
    - Result: ______________________

23. **Leaving and returning.** While step 22 prepares, go back from the book screen and open another tab. Open Downloads, then the book again.
    - Expect: the row stays. The book screen shows "Preparing download" again with no second entry in Downloads and no second transfer at the provider. Tapping Download once more changes nothing.
    - Result: ______________________

24. **App restart while preparing.** Close the app from the recents screen (swipe it away), wait a minute, open it.
    - Expect: the row is still in Downloads with the provider's name. The percent and the waiting time carry on from where they were, not from zero. The provider's dashboard still shows one item for the book. If the book became ready while the app was closed, the row turns into a normal download.
    - Result: ______________________

25. **Cancel while preparing.** Tap Cancel on the row (and, on another book, on the book screen).
    - Expect: the row goes at once, with no dialog. The book screen offers Download again. Nothing for the book is left in Downloads, the library or the app's files. The transfer **stays** in the provider's account: that is correct.
    - Result: ______________________

26. **The 30-minute state.** Use a book that stays unprepared for 30 minutes (a large one, or leave the tablet on the row for half an hour).
    - Expect: "This is taking longer than usual" with "Try again", "Plugin settings" and "Remove". "Try again" returns to "Preparing download" with the waiting time back at under a minute. "Remove" removes the row. If you remove it, the book screen offers Download again and no longer says "taking longer".
    - Result: ______________________

27. **Offline while preparing.** Start a preparing download, turn on airplane mode, and wait three minutes. Turn it off.
    - Expect: while offline the row says "Offline. Golpo will check again when you are back online." and "Waiting <m> min" keeps counting. When you are back online it asks the provider again at once, and the "Sent to ..." line returns. The provider's dashboard still shows one item.
    - Result: ______________________

28. **No notification.** With notifications allowed, start a preparing download and a normal download, or only the preparing one. Pull down the notification shade while it prepares.
    - Expect: no notification names or counts the preparing book, and none appears when it starts preparing. The notification for a normal download counts only normal downloads. When the book finally downloads, it behaves as any download.
    - Result: ______________________

29. **A fetch that stops part way.** This needs a book that nobody shares completely, so you may not meet it. On 2026-12-27 a 41 MB book stopped at 93% on TorBox. If a row stops at a percent, leave it for 5 minutes.
    - Expect: with TorBox the line says "Sent to TorBox. Stopped at <n>%: nobody is sharing the rest of the files right now." The percent and the bar stay. It never says "Waiting in its queue." after a percent was shown. With Premiumize the line stays "Sent to Premiumize. Preparing: <n>%".
    - Expect: after 5 minutes without a change the row and the book screen add "Nothing has changed for a while. You can keep waiting, cancel, or change where LibriVox downloads from in its settings." and a "Plugin settings" button beside Cancel. Nothing switches by itself.
    - Tap "Plugin settings" and set "Download from" to "LibriVox (archive.org)". Expect: within about a minute the same row downloads the book. Set "Download from" back when you finish.
    - Result: ______________________

## When you finish

- Remove `TEST-KEY` from any key row you used it in, and delete the exported log and backup files from the tablet.
- Send the lead the filled-in results, and tell the lead the app version. Do not send a key or an exported file.
- If a step fails, write what was on the screen and the minute it happened. The lead can read the rest from the plugin log and `adb logcat`.
