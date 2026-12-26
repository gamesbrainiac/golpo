# tools/brand

The app icon of Golpo is one drawing, `docs/brand/logo.svg` (a 512x512 rounded square, marigold ground, a little
audiobook with headphones and a face). `tools/brand/logo.svg` is a byte-for-byte copy that the generator reads and
re-syncs from `docs/brand/`; the test checks they match.

    make brand-icons                       # or: node tools/brand/generate.mjs
    node tools/brand/generate.mjs --vectors                  # only the vector drawables and XML, no browser
    node tools/brand/generate.mjs --preview sheet.png        # also a contact sheet: masks, sizes, light, dark, themed

The pictures are rendered by headless Chrome or Chromium (the one the plugin docs accessibility check uses; set
`GOLPO_CHROME` to override). No dependency is added.

What is written (all committed; edit the drawing or `lib.mjs`, never these files):

| Where | What |
| --- | --- |
| `app/android/app/src/main/res` | adaptive icon (`mipmap-anydpi-v26`), foreground and monochrome vector drawables, background colour, legacy `ic_launcher` and `ic_launcher_round` PNGs, store edition |
| `app/android/app/src/open/res` | the open edition's foreground (drawing a little smaller, plus the badge), monochrome layer (badge too), background colour (teal ground, marigold book) and legacy and round PNGs; Gradle merges them over the main ones |
| `app/ios/Runner/Assets.xcassets/AppIcon.appiconset` | the store edition's one opaque 1024 px picture (the single-size icon set of Xcode 14 and later, iOS 16.1 minimum); no rounding of our own |
| `app/ios/Runner/Assets.xcassets/AppIconOpen.appiconset` | the same for the open edition, with the badge; only the `Debug-open` and `Release-open` configurations of the Runner target name it (`ASSETCATALOG_COMPILER_APPICON_NAME`) |

The artwork is scaled so the whole drawing sits inside the 66 dp safe circle of the 108 dp adaptive icon
(`ADAPTIVE_SCALE` in `lib.mjs`). The notification small icon (`ic_stat_golpo`) is a separate white headphones glyph and
is not generated.

## The open badge

The open edition is the same drawing (not redrawn, not recoloured beyond its teal palette), drawn at 82 % about its centre, plus a
badge at the lower left: a cream disc with an ink rim and a plus, ringed by the ground colour. It is a shape the store
icon lacks, so it does not rely on colour. It sits where the drawing is emptiest, clear of the face, the headphones and the
bookmark, and lies inside the 66 dp safe circle (the tests measure it). In the themed layer the badge is a solid disc with the
plus cut out and a gap cut round it. The numbers are `BADGE` and `OPEN_ART_SCALE` in `lib.mjs`.

## The icon check

    node tools/brand/check.mjs [--root <repo>]

Fails, naming each problem, when either edition lacks a density (`mdpi` to `xxxhdpi`, `ic_launcher` and `ic_launcher_round`), the
foreground, background or monochrome layer, or the 1024 px iOS picture (or it has the wrong size or an alpha channel); when
an open file equals the store file; or when an open iOS configuration does not use `AppIconOpen`. `tools/brand/test` runs it in
the gate, also on a copy with a file removed. `make build-check` also refuses the store's launcher picture in an open APK and
the open one in a store APK.
