# Store edition device checklist

An owner-run check of the store edition on an Android tablet and on an iPhone. The store edition starts with no plugin, offers LibriVox and Open Library, and installs any other plugin from a file or a link, after the unverified warning. Nothing here is automatic: you do each step and write what you saw. These steps come from design D3 to D6, D9 and D15 of the change `open-store-plugins` (tasks 8.3 and 8.4). **None of them has been run on a device.** The buttons and sentences below were copied from the app's code, so a difference on the screen is a finding: write it down.

The page [flavours.md](flavours.md) says what the two editions are. This page is only about the store edition (`me.nafiulis.golpo`, shown as "Golpo").

## Before you start

- **Android:** the Samsung Galaxy Tab S8 with the store build installed: `make install-android-store` builds and installs it. The lead helps over adb for step 17 only.
- **iPhone:** a signed store build from TestFlight. Until one exists, do only the Android steps and write "no iPhone build yet" on the iPhone lines.
- A step with **[Android]** is for the tablet only, **[iPhone]** for the phone only, and **[both]** for both. Do a **[both]** step once on each device.
- Start from a copy of the app with no plugin: delete the app and install it again, or, if it holds plugins, remove each one under Settings, Plugins, tap the plugin, **Remove plugin**, **Remove**. A fresh install of the store build starts with no plugin.
- A stable Wi-Fi connection. No provider account, no key and no store account is needed. Steps that need a LibriVox download through TorBox or Premiumize are in [librivox-debrid-device-checklist.md](librivox-debrid-device-checklist.md); step 23 here points to it.
- A computer with Node 22 or newer and a GitHub account, to make the test plugins (next section).
- A pen or the notes app. Each step has a line for the result: write "pass" or "fail" and what you saw.

## Making the test plugins (on the computer, once)

You need three things: a plugin to install from a file, the same plugin to install from a link, and a plugin that can "sign in". None of them is signed, so the app installs each as **unverified**. All three are made with the plugin SDK of this repository, so no npm download is needed.

### Make 1. Build the SDK

In the repository, build the SDK:

```sh no-check
npm --prefix packages/plugin_sdk ci
npm --prefix packages/plugin_sdk run build
```

### Make 2. A folder and a short name for the command

Make a folder for the files and give the SDK command a short name. Replace `<repository>` with the path of the Golpo checkout:

```sh no-check
mkdir ~/store-checks && cd ~/store-checks
alias golpo-plugin='node <repository>/packages/plugin_sdk/bin/golpo-plugin.js'
```

### Make 3. Plugin A, "Device Check"

For the file and the link (steps 7, 10 and 11).

```sh no-check
golpo-plugin init device-check --id org.example.devicecheck --name "Device Check"
cd device-check
golpo-plugin build
golpo-plugin pack --allow-unsigned --out ../device-check.golpo
golpo-plugin pack --unpacked --allow-unsigned --out ../device-check-files
cd ..
```

You now have `device-check.golpo` (a package) and the folder `device-check-files` with `manifest.json` and `plugin.js` (the two plain files). `--allow-unsigned` is what makes the package unsigned: without it the command warns and still packs. `golpo-plugin verify --allow-unsigned device-check.golpo` should say "valid".

### Make 4. Plugin B, "Fake LibriVox"

A stranger's package that uses a Golpo id. Step 8 must refuse it.

```sh no-check
golpo-plugin init fake-librivox --id org.golpo.librivox --name "Fake LibriVox"
cd fake-librivox
golpo-plugin build
golpo-plugin pack --allow-unsigned --out ../fake-librivox.golpo
cd ..
```

### Make 5. Plugin C, "Sign-in Check"

For step 12. Make the project:

```sh no-check
golpo-plugin init sign-in-check --id org.example.signin --name "Sign-in Check"
cd sign-in-check
```

Replace the whole of `src/golpo-grants.d.ts` with:

```ts
interface GolpoHostGrants {
  apiVersion: '1.0';
  network: true;
  secureStorage: true;
  account: true;
}
```

Replace the whole of `src/index.ts` with the text below, and change `OWNER` to your GitHub user name in all three places (lower case, as GitHub shows it in `OWNER.github.io`):

```ts
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { AccountSummary, AcquireResult } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['account'],
    permissions: { network: ['OWNER.github.io'], signIn: ['OWNER.github.io'], secureStorage: true },
  },
  {
    async signIn(): Promise<void> {
      await host.auth.openSignIn({ url: 'https://OWNER.github.io/store-checks/start.html' });
      await host.secureStorage.set('signed_in', 'yes');
    },
    async signOut(): Promise<void> {
      await host.secureStorage.remove('signed_in');
    },
    async getAccount(): Promise<AccountSummary> {
      const on = (await host.secureStorage.get('signed_in')) === 'yes';
      return on ? { signedIn: true, displayName: 'Test account' } : { signedIn: false };
    },
    async acquire(): Promise<AcquireResult> {
      throw new host.PluginError('not-entitled', 'This test plugin has nothing to get');
    },
  },
);
```

In `manifest.json` change `"capabilities"` to `["account"]` and `"permissions"` to `{ "network": ["OWNER.github.io"], "signIn": ["OWNER.github.io"], "secureStorage": true }` (again with your user name). Then:

```sh no-check
golpo-plugin validate
golpo-plugin build
golpo-plugin pack --allow-unsigned --out ../sign-in-check.golpo
cd ..
```

The plugin "signs in" when the sign-in page reaches the callback address. The conformance suite (`golpo-plugin test --conformance`) does not pass for it, because `acquire` always refuses. The app does not need it to.

### Make 6. Serve the files

The app downloads a plugin only over `https` on port 443, with no user name in the address, and it refuses an address that leads to a local or private network. So `python3 -m http.server`, `http://` and `192.168...` do not work. A GitHub address does. The simplest way is GitHub Pages:

1. On GitHub, make a **public** repository called `store-checks` under your own account, and in Settings, Pages, publish the branch `main`, folder `/ (root)`.
2. Put these files in it: `device-check.golpo`, the folder `device-check-files` (with `manifest.json` and `plugin.js`), `sign-in-check.golpo`, and the page `start.html` below.
3. Wait a minute, then open `https://OWNER.github.io/store-checks/device-check.golpo` in a browser. It should download a file.

`start.html` is the "store's sign-in page". It sends the browser to the store edition's callback address of Plugin C. (The open edition's address is `golpo-open-plugin://callback/...`, so this page does not sign in there.)

```html
<!doctype html>
<meta charset="utf-8">
<title>Sign-in check</title>
<p>This is a test sign-in page. If the app does not come back by itself, tap the link.</p>
<p><a href="golpo-plugin://callback/org.example.signin?code=test">Go back to Golpo</a></p>
<script>location.href = 'golpo-plugin://callback/org.example.signin?code=test';</script>
```

The three addresses you will paste into the app (replace `OWNER`):

- package link: `https://OWNER.github.io/store-checks/device-check.golpo`
- two-file link: `https://OWNER.github.io/store-checks/device-check-files/manifest.json`
- sign-in plugin link: `https://OWNER.github.io/store-checks/sign-in-check.golpo`

### Make 7. Get the files onto the device

(steps 7 and 8): `device-check.golpo` and `fake-librivox.golpo`. On the tablet, copy them to its Downloads folder by USB or Drive. On the iPhone, send them with AirDrop or put them in iCloud Drive, and open them from the Files app. The app's picker offers every file type, so a `.golpo` file is not hidden. If the iPhone greys it out, write that down.

## What you restore afterwards

- Remove Device Check, Sign-in Check and every other test plugin you installed (Settings, Plugins, the plugin, **Remove plugin**, **Remove**). Sign out of Sign-in Check first (step 13).
- Turn airplane mode off (steps 21 and 22).
- Set the system to its normal state: no Wi-Fi change, no text size change.
- Delete the three `.golpo` files from the device, and make the GitHub repository `store-checks` private or delete it.
- Do not post anything on GitHub (step 15 stops before that).

## The steps

### A. First start with no plugin

1. **[both] Fresh start.** Open the app. Tap **Library**.
   - Expect: the title "Your library is empty", the sentence "Add audiobooks from your device, or add a plugin to find books online." and two buttons: **Import audiobooks** (first) and **Add a plugin**. No pop-up and no welcome screen.
   - Result: ______________________

2. **[both] Search.** Tap **Search**. Do not type.
   - Expect: "Search looks in your library. Add a plugin to search catalogues too." and an **Add a plugin** button.
   - Result: ______________________

3. **[both] Settings, About.** Tap **Settings**. Scroll to **About** and tap it.
   - Expect, in this order: "Store edition", a row "Version" with the version and build number, and the line "Plugins can be installed from links.", then "Open-source licences".
   - Expect: no word that names another edition, a download site, a store or a releases page. (The text "Open-source licences" is about licences and is fine.)
   - Expect: no "Check for updates" switch and no update banner.
   - Result: ______________________

### B. The offered plugins

4. **[both] The empty Plugins screen.** In Settings, tap **Plugins**.
   - Expect: "No plugins installed", the sentence "Add a plugin to search and get audiobooks and texts from more places.", then the heading "Plugins from Golpo" with two entries, **LibriVox** and **Open Library**, each with one sentence and the state "Not installed" and an **Install** button, then the button **Add plugin**. No "Restore built-in plugins" and no Project Gutenberg.
   - Result: ______________________

5. **[both] Decline.** Tap **Install** on LibriVox. A sheet "Install LibriVox?" opens. Read it, then tap **Cancel**.
   - Expect on the sheet: the badge "Golpo", the list of what LibriVox can access, and **no** line "Unverified plugin — Golpo cannot confirm who made this" and no tick box. After Cancel the entry still says "Not installed". Nothing is installed.
   - Result: ______________________

6. **[both] Install LibriVox.** Tap **Install** on LibriVox again, then **Install** on the sheet.
   - Expect: a message "LibriVox is installed". The list now shows LibriVox as enabled with the badge "Golpo", and "Plugins from Golpo" still offers Open Library. Open **Library** and **Search**: the Library text now says "Add audiobooks from your device to start listening." and has no "Add a plugin" button, and Search says "Search your library and every plugin you have turned on at once."
   - Result: ______________________

   Do the same for Open Library if you want it for later steps. It is not needed.

### C. An unsigned plugin from a file

7. **[both] Install from a file.** Settings, Plugins, **Add plugin**. Scroll to "Install from a link". Tap **Choose a package file** and pick `device-check.golpo`.
   - Expect on the Add plugin screen: the heading "Plugins from Golpo" above, and below it "Install from a link" with the text "Plugins from a link are not checked by Golpo. Only add a plugin from someone you trust; you will see what it can access before it is installed."
   - Expect on the sheet "Install Device Check?": the name and version "Device Check 0.1.0", "By Your Name", the line "Unverified plugin — Golpo cannot confirm who made this" and a tick box "I understand the risk". **Install** is dimmed until you tick the box. The access list names `books.example.org`.
   - Tap **Cancel** first. Expect: "The install was cancelled and nothing was changed". Pick the file again, tick the box, tap **Install**.
   - Expect: "Installed Device Check". In the list, Device Check shows the badge "Unverified".
   - Result: ______________________

8. **[both] A package that uses a Golpo id.** First remove LibriVox so its id is free: tap LibriVox, **Remove plugin**, **Remove**. Then Add plugin, **Choose a package file**, `fake-librivox.golpo`.
   - Expect: the message "This plugin uses the id of a Golpo plugin, but it was not made by Golpo", **no** consent sheet, and nothing installed. LibriVox still shows "Not installed" under "Plugins from Golpo".
   - Install LibriVox from "Plugins from Golpo" again afterwards if you need it.
   - Result: ______________________

### D. An unsigned plugin from a link

9. **[both] A link that is not secure.** In Add plugin, tap the field "Plugin package, manifest or repository link", type `http://example.org/device-check.golpo` and tap **Install from link**.
    - Expect: "Plugins can only be downloaded over a secure connection". Nothing is installed.
    - Result: ______________________

10. **[both] A package link.** If Device Check is installed, remove it first (Device Check, **Remove plugin**, **Remove**). Clear the field, paste the package link and tap **Install from link**.
    - Expect: the same sheet as in step 7, with the unverified line and the tick box. Tick, tap **Install**. Expect "Installed Device Check" and the badge "Unverified". Open the plugin: its screen has an "Updates" card.
    - Result: ______________________

11. **[both] A two-file link.** Remove Device Check again. Paste the two-file link (the address of `manifest.json`) and tap **Install from link**.
    - Expect: the same sheet and result as in step 10. This route takes the bundle from beside the manifest.
    - Result: ______________________

### E. Sign-in returning to the app

12. **[both] Sign in.** Install Sign-in Check: paste the sign-in plugin link, tap **Install from link**, tick "I understand the risk", **Install**. Open Sign-in Check and tap **Sign in**.
   - Expect first a sheet "Unverified plugin" with the sentences "Golpo has not verified Sign-in Check. Golpo cannot confirm who made this plugin or what it does with your account." and "Sign-in Check will see the account you sign in to on OWNER.github.io.", and the buttons **Continue to sign in** and **Cancel**. Tap **Continue to sign in**. On the iPhone the system may also ask whether the app may sign in with github.io: tap **Continue**.
   - Expect: the browser sheet opens on the test page, then closes by itself and Golpo is in front again. If it does not come back, tap "Go back to Golpo" on the page. (Write down which of the two happened.)
   - Expect: the plugin's account card shows "Test account" and a **Sign out** button.
   - Result: ______________________

13. **[both] Sign out.** Tap **Sign out**, then **Sign out** on "Sign out of Sign-in Check?".
   - Expect: the card shows **Sign in** again. Cancel in the same dialog keeps you signed in.
   - Result: ______________________

14. **[both] Cancel on the browser sheet.** Tap **Sign in**, **Continue to sign in**, and close the browser sheet with its own Close or Cancel button before the page loads, or with the back gesture.
   - Expect: you are back in Golpo, still signed out, with no crash and no half sign-in.
   - Result: ______________________

### F. Reporting a plugin

15. **[both] Up to the filled-in page, and not further.** Open Settings, Plugins, Device Check (install it again as in step 7 or 10 if it is gone). Scroll to the end. Under the heading "Help" is the button **Report a problem with this plugin**, with "Opens GitHub in your browser. You need a GitHub account, and reports are public." under it. Tap the button.
    - Expect: a sheet "Open this link?" with the sentence "GitHub gets this address when you choose Open. It holds only the plugin's name and version. Your report is public, needs a GitHub account and is sent only when you post it there." and the full address `https://github.com/gamesbrainiac/golpo/issues/new?title=...&body=...`. Read the address: it holds `Device%20Check` and `0.1.0` and no other detail of yours (no account, book, device or edition).
    - Tap **Cancel**. Expect: the sheet closes and nothing opens. Tap the button again, then **Open**.
    - Expect: the browser opens GitHub's "New issue" form. The title reads "Problem with plugin: `Device Check` `0.1.0`" and the text starts "Plugin: `Device Check`", "Version: `0.1.0`", then "What went wrong?" and "Please leave out passwords, keys and other private details." Without a GitHub login you see the GitHub sign-in page first.
    - **Do not tap "Submit new issue".** Close the browser tab and return to Golpo. Expect: the plugin screen is as you left it. Look at `https://github.com/gamesbrainiac/golpo/issues` afterwards: no new issue from you.
    - Result: ______________________

16. **[both] Also on a Golpo plugin.** Repeat the first part of step 15 (up to the sheet, then **Cancel**) on LibriVox.
    - Expect: the same button and sheet, with `LibriVox` and its version in the address.
    - Result: ______________________

### G. Update over an older store build

These steps need an older store build that had plugins installed. The lead names the build: on Android it is installed over the new one with adb by the lead, on the iPhone it is an earlier build in TestFlight.

17. **[both] Prepare the old build.** Install the older build on a clean device. Check that LibriVox and Open Library are installed under Settings, Plugins. Open LibriVox, tap its "Download from" row and choose "LibriVox (archive.org)" or any other route (note which). Import one audiobook into the Library. Note the plugin versions.
    - Result: ______________________

18. **[both] Update to the new store build.** Install the new build over the old one (Android: the lead; iPhone: TestFlight, **Update**). Open the app. Settings, Plugins.
    - Expect: no consent sheet opens by itself. LibriVox and Open Library are still installed and enabled, as the old build left them. LibriVox's "Download from" shows the route you chose. The audiobook is still in the Library. "Plugins from Golpo" is not shown above the list, as the list is not empty.
    - If the old build also had Project Gutenberg installed, write what the new build shows for it.
    - If a plugin says "Update available", open it: the "Updates" card offers an **Update**. A newer version that asks for more access first shows "New access" and waits for you.
    - Result: ______________________

### H. Remove and install again

19. **[both] Remove and restart.** Tap LibriVox, **Remove plugin**. Expect the title "Remove LibriVox?" and the text that everything it stored goes and downloaded books stay. Tap **Remove**. Expect "Removed LibriVox". Close the app completely (swipe it away) and open it again. Settings, Plugins.
    - Expect: LibriVox is not installed and "Plugins from Golpo" (Add plugin screen too) offers it with **Install**. It does not come back by itself.
    - Result: ______________________

20. **[both] Install it again.** Tap **Install** on LibriVox and accept the sheet.
    - Expect: the consent sheet appears again, as for a first install. After "LibriVox is installed", open LibriVox: its settings are the defaults (for example "Download from" shows "LibriVox (archive.org)"), not what you chose in step 17.
    - Result: ______________________

### I. Install while offline

21. **[both] An offered plugin offline.** Make sure Open Library is not installed (Install shows). Turn on airplane mode. Tap **Install** on Open Library and accept the sheet.
    - Expect: "Open Library is installed". It needs no network.
    - Result: ______________________

22. **[both] A link offline.** Still in airplane mode: Add plugin, paste the package link, tap **Install from link**.
    - Expect: "The plugin could not be downloaded right now. Check your connection and try again." Nothing is installed.
    - Turn airplane mode off, tap **Install from link** again. Expect the consent sheet.
    - Result: ______________________

### J. Two messages that depend on the data

23. **[both] A stuck download.** This needs your own TorBox or Premiumize key, so it is the same check as step 29 of [librivox-debrid-device-checklist.md](librivox-debrid-device-checklist.md). Do that step (a book that stops at a percent; leave it for 5 minutes) on the store build. Other plugin installs are not needed: LibriVox is installed as in steps 5 and 6.
    - Expect: after 5 minutes without a change the row in Downloads and the book screen say "Nothing has changed for a while. You can keep waiting, cancel, or change where LibriVox downloads from in its settings." and show a **Plugin settings** button beside **Cancel**. Nothing switches by itself.
    - Write "no provider account" and skip, if you have none.
    - Result: ______________________

24. **[both] A chapter suggestion.** This needs a book whose text is one chapter off. The lead prepares it: the audiobook is "Beacon Second Reader" (68 chapters) and the text is a TXT or EPUB file of the same book with one extra chapter title in its middle, as the example "text 1 to 5, 5.5, 6 to 8 against audio 1 to 9" of [chapter-matching.md](chapter-matching.md) ("A shift the lengths show"). The app only suggests when at least 8 chapters match, so a short text gives nothing. Import the book. On the book's screen, in the "Companion text" card tap **Add a file**, choose the text file, and wait for "Preparing the text" to end.
    - Expect: the card shows the line "From audio chapter N on, the text seems to be one chapter off." (N is the chapter where the extra one sits), with the buttons **Move it by one chapter** and **Leave it**. Nothing has moved. **Review chapter matches** shows the same line.
    - Tap **Move it by one chapter**. Expect: the card says how many later chapters moved, and an **Undo** is on the card. Tap **Undo**: the matches are as before and the line is back.
    - Tap **Leave it**: the line goes from the card and the review screen and stays gone after a restart.
    - If there is no line, write what the card says (for example "34 of 68 chapters matched") and tell the lead.
    - Result: ______________________

## When you finish

- Do the restore list ("What you restore afterwards") above.
- Send the lead the filled-in results and the app version of each device (Settings, About). Do not send a key or an exported file.
- If a step fails, write what was on the screen and the minute it happened. The lead can read the rest from the plugin log and from adb.
