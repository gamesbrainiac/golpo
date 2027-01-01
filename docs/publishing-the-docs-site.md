# Publishing the project site

For the maintainer. This page is outside `docs/plugins/`, so it is never part of the published site.

The site is the landing page (`index.html`) and the plugin author docs (`docs/plugins/` only; their start page is
`README.html`). It is served by GitHub Pages from the `gh-pages` branch at
<https://nafiulis.me/golpo/>. The site lives under the `/golpo/` path, so every link in it is relative. Nothing here
pushes by itself: there is no deploy job and no deploy script. Every step below is a plain command that you run.

## 1. Build and check

From the repository root:

```sh
npm --prefix packages/plugin_sdk ci
make docs-site
```

`make docs-site` does four things:

1. Removes `build/docs-site` (git-ignored, never committed on `main`) and builds the site into it with
   `npm run docs:build -- --landing` of `packages/plugin_sdk`. That writes the docs pages, the landing page as
   `index.html`, and the landing page's files under `landing/`: its pictures and the Sora and Inter fonts.
2. Adds an empty `.nojekyll` file, so GitHub Pages serves the files as they are.
3. Runs `npm run check:docs-site`, the check over the built folder: only pages and assets of `docs/plugins/` and the
   landing page's own files are in it (each picture the same bytes as its golden picture, each font the same bytes as
   the app's); the landing page has a Content-Security-Policy that allows nothing from outside, names its inline
   script and style by hash, and has no inline style or event attribute; every image has alt text, a size and lazy
   loading below the fold; every relative link, anchor, style, script and image resolves inside it; no link starts with `/`; no absolute local
   path or `file://` address is in the text. It also fails on internal text, such as a ticket id or the name of a plan
   (the rules are in `packages/plugin_sdk/scripts/public-text.mjs`).
4. Prints the page, file and link counts.

Two builds of the same commit give identical bytes (`packages/plugin_sdk/test/docs-site.test.ts` checks this), so a
second publish of an unchanged tree shows no diff.

Before you publish, `cd packages/plugin_sdk && npm run check:docs` runs the source checks (code samples, generated
reference pages, link and anchor check of the Markdown, style, accessibility).

## 2. Publish to `gh-pages`

Publishing is your action: it makes the new pages public. Use a separate worktree so your working copy is untouched:

```sh
git fetch origin
git worktree add ../golpo-pages origin/gh-pages --detach
rm -rf ../golpo-pages/* ../golpo-pages/.nojekyll
cp -R build/docs-site/. ../golpo-pages/
git -C ../golpo-pages add -A
git -C ../golpo-pages status --short      # read it: only docs pages should change
git -C ../golpo-pages commit -m "docs: publish the plugin docs site"
git -C ../golpo-pages push origin HEAD:gh-pages
git worktree remove ../golpo-pages
```

(`rm -rf ../golpo-pages/*` leaves the `.git` file of the worktree alone.) GitHub Pages rebuilds within a minute or two.
Open <https://nafiulis.me/golpo/> and click through to a guide and a reference page.

## 3. Undo it

Put the previous site back; the history of `gh-pages` keeps every published version:

```sh
git fetch origin
git log --oneline origin/gh-pages            # find the commit before the bad one
git worktree add ../golpo-pages origin/gh-pages --detach
git -C ../golpo-pages revert --no-edit <bad-commit>
git -C ../golpo-pages push origin HEAD:gh-pages
git worktree remove ../golpo-pages
```

To take the whole site offline, turn Pages off in the repository settings (Settings, Pages, Source: none). That is a
GitHub setting, so it is yours to change; deleting `gh-pages` also stops the site.

## The landing page

The landing page is built by `packages/plugin_sdk/src/docs/landing.ts` from the approved mockup (a dark page with
galleries of app pictures). Its pictures are not drawn by hand: they are the reference pictures of the golden tests in
`app/test/landing/` (`app/test/landing/goldens/*.png`), so the page and the tests share one copy. The tests draw the real
screens in the dark theme with the bundled fonts, with public-domain books and our own covers
(`app/test/landing/covers/`, made by `make.py` there), and with LibriVox read from `plugins/org.golpo.librivox/manifest.json`.

**When a screen on the landing page changes** (any screen in the pictures: library, player, text page, reading settings,
Recap tab, the question before text is sent, sleep timer, bookmarks, search, the install prompt, downloads), the normal
check fails in `app/test/landing/landing_pictures_test.dart` until you renew the pictures:

1. Run `make landing-shots` (it needs a Mac; it renews exactly those pictures and nothing else).
2. Look at every changed picture in `app/test/landing/goldens/`.
3. Read the words on the page against the change (`landing.ts`: the captions, the lead lines, the questions), and correct
   what is no longer true. The page must claim nothing the app does not do, nothing unreleased and nothing untested.
4. Run `make docs-site`.

**Waiting for a release:** this sentence is not on the page: "Golpo Open also offers Audnexus, for narrators and series."
The page must claim nothing unreleased, and no released Golpo Open offers the plugin yet. With the first release that does,
put the sentence back into `landing.ts`, in the lead of "Plugins go looking." after the sentence about LibriVox and Open
Library. In the same change, take `/Audnexus/i` out of the kept-out words in
`packages/plugin_sdk/test/docs-landing.test.ts`, and delete this paragraph and the comment beside that lead.

A new screen or feature that the page should show is a change to the test and to `landing.ts` together.

## What `main` holds

`main` holds the Markdown sources, the builder (`packages/plugin_sdk/src/docs/`) and the landing page's pictures (the golden
pictures). The built HTML exists only in `build/docs-site` (ignored) and on `gh-pages`.
