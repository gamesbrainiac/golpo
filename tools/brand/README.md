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
| `app/android/app/src/open/res` | the open edition's foreground, background colour (teal ground, marigold book) and legacy PNGs; Gradle merges them over the main ones |
| `app/ios/Runner/Assets.xcassets/AppIcon.appiconset` | one opaque 1024 px picture (the single-size icon set of Xcode 14 and later, iOS 16.1 minimum); no rounding of our own |

The artwork is scaled so the whole drawing sits inside the 66 dp safe circle of the 108 dp adaptive icon
(`ADAPTIVE_SCALE` in `lib.mjs`). The notification small icon (`ic_stat_golpo`) is a separate white headphones glyph and
is not generated. iOS has no open-edition scheme yet, so both editions share the iOS icon.
