import { isAbsolute, posix, relative, resolve, sep } from 'node:path';

/** The folders of a build: the docs source, and the repository root that includes may read from. */
export interface Layout {
  readonly docsDir: string;
  readonly repoRoot: string;
}

/** The layout of a docs folder. The repository root is `<docs>/../..`, as in `docs/plugins`. */
export function layoutFor(docsDir: string): Layout {
  const docs = resolve(docsDir);
  return { docsDir: docs, repoRoot: resolve(docs, '..', '..') };
}

export function toPosix(path: string): string {
  return path.split(sep).join('/');
}

/** True when `path` is `dir` itself or lies under it. */
export function isInside(dir: string, path: string): boolean {
  const rel = relative(dir, path);
  return rel === '' || (!isAbsolute(rel) && rel !== '..' && !rel.startsWith(`..${sep}`));
}

/** The name of a file in diagnostics: relative to docs/plugins for pages, relative to the repository otherwise. */
export function labelOf(layout: Layout, path: string): string {
  return isInside(layout.docsDir, path)
    ? toPosix(relative(layout.docsDir, path))
    : toPosix(relative(layout.repoRoot, path));
}

/** The HTML file a page (relative to docs/plugins, posix) is written to. */
export function htmlNameOf(page: string): string {
  return page.replace(/\.md$/, '.html');
}

/** A relative link from the HTML file of `fromPage` to the output file `toOut` (both relative to the output root). */
export function hrefFrom(fromPage: string, toOut: string): string {
  return posix.relative(posix.dirname(htmlNameOf(fromPage)), toOut);
}
