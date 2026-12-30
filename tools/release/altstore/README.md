# AltStore source assets (placeholders)

Everything in this folder is what the AltStore / SideStore source of Golpo Open (the sideloaded iPhone edition) shows:
icon, screenshots, tint colour, description, permission texts. **All of it is a PLACEHOLDER** until the owner replaces it.
`make release-check-source TAG=v<version>` checks that every picture the source names is here, is a PNG and has the
right size (it fails with one sentence per problem). `make release-publish` of a stable release copies the pictures that the source names to the releases
repository under `altstore/art/`, in the same commit as the source and only when they differ from what is there; the source
names them there (`.../main/altstore/art/<file>`) and the check matches them by file name. A pre-release does not.

**It refuses the placeholder screenshots** before it asks for anything secret: a picture is a placeholder when its SHA-256 is in
`placeholders.sha256` (written by `make altstore-art`). To go on, replace the screenshots with real ones, or, if the
placeholders are what you want shown, delete their lines from that file; commit, and tag the new commit. A placeholder drawn by
hand is not recognised: do not.

| File | What it is now | Replace with | How it is made now |
|---|---|---|---|
| `icon.png` | the open edition's real app icon, so not a placeholder: (teal ground, marigold book, badge) | normally keep it; any square opaque PNG, 512 x 512 px (256 to 1024 accepted) | `node tools/brand/generate.mjs` (`make brand-icons`), from `docs/brand/logo.svg`; never drawn by hand |
| `screenshot-1.png` to `screenshot-3.png` | PLACEHOLDER: plain brand pictures (icon, one sentence, a footer saying they are not screens of the app) | real screenshots of the iPhone app: PNG, portrait, 1290 x 2796 px (iPhone 6.7 inch; 600 to 2000 px wide and 1.5 to 2.5 times as high is accepted), 1 to 10 of them; use fictional or public-domain content, no real person, no third-party cover art | `make altstore-art` (`node tools/release/altstore-art.mjs`, needs Chrome or Chromium) |
| `base.json` | PLACEHOLDER texts (see below) | the owner's wording | written by hand |

The three pictures and the icon together are about 0.3 MB. Keep binary files small: the repository keeps them forever.

## `base.json`

The fixed part of the source that `tools/release/altstore.mjs add --base tools/release/altstore/base.json` starts the
first release from (it adds the version entries; `--source` takes over after that). It holds:

- `name`, `identifier`, `subtitle`, `description`, `website`, `iconURL`: the source itself.
- `apps[0]`: the app. `localizedDescription` is the description AltStore shows: short, plain, true today (an audiobook
  player for your own files with optional plugins; no Cast on iPhone; downloads only while the app is open; the 7-day
  refresh). Change it when the app changes: do not promise anything that is not built. `developerName` is taken from the
  licence (`LICENSE`); replace it if the owner wants another name shown.
- `tintColor` and `apps[0].tintColor`: `#0E6B5E`, the open edition's teal. A test compares it with the brand palette
  (`tools/brand/lib.mjs`), so change the palette, not this value alone.
- `apps[0].screenshotURLs`: the three pictures above.
- `apps[0].appPermissions.privacy`: one plain-language text for each `NS...UsageDescription` key of the iOS
  `Info.plist` files. The app declares two today (`NSLocalNetworkUsageDescription`, the listener's own AI server;
  `NSSpeechRecognitionUsageDescription`, the text-position matching). `test/altstore-assets.test.mjs` compares the
  keys with the plist files and fails when a key is added there and not here, so a new permission cannot be forgotten.
  Write each text to say the same as the app's own string, in words a person reads before installing.
- `apps[0].appPermissions.entitlements`: the one place for the entitlement list (an array of plain sentences). It is empty
  now: the iOS project has no entitlement files yet. Task 3.8 audits the entitlement files and fills it.

`versions` is not here: `altstore.mjs add` writes it, one entry per release.
