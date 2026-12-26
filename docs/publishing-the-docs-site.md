# Publishing the plugin docs site

For the maintainer. This page is outside `docs/plugins/`, so it is never part of the published site.

The plugin author docs (`docs/plugins/` only) are served by GitHub Pages from the `gh-pages` branch at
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
   `npm run docs:build` of `packages/plugin_sdk`.
2. Adds an empty `.nojekyll` file, so GitHub Pages serves the files as they are.
3. Runs `npm run check:docs-site`, the check over the built folder: only pages and assets of `docs/plugins/` are in it;
   every relative link, anchor, style, script and image resolves inside it; no link starts with `/`; no absolute local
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

## What `main` holds

`main` holds the Markdown sources and the builder (`packages/plugin_sdk/src/docs/`). The built HTML exists only in
`build/docs-site` (ignored) and on `gh-pages`.
