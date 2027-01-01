# Tasks

## 1. The overview

- [x] 1.1 The overview, the pages behind it and the routes for narrow windows, after D1 to D4 and D6: feature files first, then the rows, the state lines and a page for each section that has none; every test and journey that reached a control on the Settings tab goes through its page; the landing page's pictures and the guides are renewed where they show or name the old page (verify: `cd app && fvm flutter test test/features/settings test/features/downloads test/features/plugins test/bdd test/e2e`, goldens looked at in light and dark and at text size 200 %; model: opus; depends: none)
- [x] 1.2 Overview and page side by side on a wide window, after D5 (verify: `cd app && fvm flutter test test/features/settings test/shell` with tests for turning the device, going back and a link into a section, goldens looked at on a tablet in light and dark; model: opus; depends: 1.1)
- [x] 1.3 Nothing typed is lost without a word: the AI summaries page asks before it drops input that is not saved, on going back, on a tap on another row beside it, on another tab of the app and on "Add another source" (found by 1.2: today the page only says "Not saved yet"); a key that was typed is never shown in the question; spec scenarios first (verify: `cd app && fvm flutter test test/features/settings test/bdd/features/settings-overview`; model: opus; depends: 1.2)
