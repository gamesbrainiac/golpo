import {
  appendFileSync,
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { addressesOf, checkSite } from "../src/docs/check-site.js";
import {
  buildDocs,
  landingSourcesFor,
  writeExpandedPages,
} from "../src/docs/site.js";
import { scanText } from "../scripts/public-text.mjs";

// The check over the built docs site (the folder `make docs-site` publishes under /golpo/). Each test plants one
// failure in a copy of the real built site and expects the check to name it.
const here = dirname(fileURLToPath(import.meta.url));
const docs = resolve(here, "../../../docs/plugins");
const repoDocs = resolve(here, "../../../docs");

let scratch: string;
let pristine: string;
let site: string;

function build(out: string): void {
  const result = buildDocs({
    docsDir: docs,
    outDir: out,
    landing: landingSourcesFor(resolve(docs, "../..")),
  });
  expect(result.diagnostics).toEqual([]);
  writeFileSync(join(out, ".nojekyll"), "");
}

function filesUnder(dir: string, prefix = ""): string[] {
  return readdirSync(dir, { withFileTypes: true })
    .flatMap((e) =>
      e.isDirectory()
        ? filesUnder(join(dir, e.name), `${prefix}${e.name}/`)
        : [`${prefix}${e.name}`],
    )
    .sort();
}

function copyTree(from: string, to: string): void {
  for (const file of filesUnder(from)) {
    const target = join(to, file);
    mkdirSync(dirname(target), { recursive: true });
    copyFileSync(join(from, file), target);
  }
}

beforeAll(() => {
  scratch = mkdtempSync(join(tmpdir(), "golpo-site-test-"));
  pristine = join(scratch, "pristine");
  build(pristine);
});

afterAll(() => {
  rmSync(scratch, { recursive: true, force: true });
});

beforeEach(() => {
  site = join(scratch, "site");
  rmSync(site, { recursive: true, force: true });
  copyTree(pristine, site);
});

const scan = (name: string, text: string): string[] => scanText(name, text);
const problems = (): string[] => [...checkSite(site, docs, scan).problems];

describe("the built docs site", () => {
  it("passes on the real docs, with every page and a landing page that links to each", () => {
    const report = checkSite(site, docs, scan);
    expect(report.problems).toEqual([]);
    expect(report.pages).toBeGreaterThanOrEqual(20);
    expect(report.links).toBeGreaterThan(100);
  });

  it("is the same bytes when built twice", () => {
    const second = join(scratch, "second");
    rmSync(second, { recursive: true, force: true });
    build(second);
    const names = filesUnder(pristine);
    expect(filesUnder(second)).toEqual(names);
    for (const name of names) {
      expect(
        readFileSync(join(second, name)).equals(
          readFileSync(join(pristine, name)),
        ),
        name,
      ).toBe(true);
    }
  });

  it("holds only pages of docs/plugins, the landing page's own files, plus .nojekyll", () => {
    for (const name of filesUnder(site)) {
      expect(
        name === ".nojekyll" ||
          name.endsWith(".html") ||
          name.startsWith("landing/pictures/") ||
          name.startsWith("landing/fonts/"),
        name,
      ).toBe(true);
    }
  });

  it("fails when a file from the rest of docs/ is in the output", () => {
    copyFileSync(
      join(repoDocs, "first-device-test.md"),
      join(site, "first-device-test.md"),
    );
    writeFileSync(
      join(site, "search.html"),
      "<!doctype html><p>not a plugin page</p>",
    );
    const found = problems();
    expect(
      found.some(
        (p) =>
          p.startsWith("first-device-test.md:") &&
          p.includes("must not be in the site"),
      ),
    ).toBe(true);
    expect(
      found.some(
        (p) =>
          p.startsWith("search.html:") && p.includes("must not be in the site"),
      ),
    ).toBe(true);
  });

  it("fails when a page links to a page that is not part of the site", () => {
    appendFileSync(
      join(site, "guides/search.html"),
      '<a href="../acquisition.html">acquisition</a>\n',
    );
    expect(
      problems().some(
        (p) =>
          p.includes("guides/search.html") && p.includes("does not resolve"),
      ),
    ).toBe(true);
  });

  it("fails when a link starts with a slash, which breaks under /golpo/", () => {
    appendFileSync(
      join(site, "guides/search.html"),
      '<a href="/guides/source.html">x</a>\n',
    );
    expect(problems().some((p) => p.includes('starts with "/"'))).toBe(true);
  });

  it("fails on a missing file, a missing anchor, a missing style, script and image", () => {
    appendFileSync(
      join(site, "guides/search.html"),
      [
        '<a href="nowhere.html">a</a>',
        '<a href="source.html#no-such-heading">b</a>',
        '<link rel="stylesheet" href="site.css">',
        '<script src="app.js"></script>',
        '<img src="images/none.png" alt="">',
        '<a href="#no-such-id">c</a>',
        "",
      ].join("\n"),
    );
    const found = problems();
    expect(
      found.filter(
        (p) =>
          p.includes("guides/search.html") && p.includes("does not resolve"),
      ),
    ).toHaveLength(4);
    expect(found.some((p) => p.includes('no anchor "#no-such-heading"'))).toBe(
      true,
    );
    expect(found.some((p) => p.includes('no anchor "#no-such-id"'))).toBe(true);
  });

  it("fails on a file: address, any other scheme and a link that leaves the folder", () => {
    appendFileSync(
      join(site, "guides/search.html"),
      '<a href="file:///etc/hosts">a</a>\n<a href="javascript:void(0)">b</a>\n<a href="../../outside.html">c</a>\n',
    );
    const found = problems();
    expect(found.filter((p) => p.includes("scheme"))).toHaveLength(2);
    expect(found.some((p) => p.includes("leaves the site folder"))).toBe(true);
  });

  it("allows its own embedded tab icon and no other embedded address", () => {
    expect(readFileSync(join(site, "README.html"), "utf8")).toContain(
      'rel="icon"',
    );
    expect(problems()).toEqual([]);
    appendFileSync(
      join(site, "guides/search.html"),
      '<img alt="" src="data:image/svg+xml,%3Csvg%3E">\n',
    );
    expect(problems().filter((p) => p.includes("scheme"))).toHaveLength(1);
  });

  it("fails when internal text leaks an absolute local path or a file:// address", () => {
    appendFileSync(
      join(site, "guides/source.html"),
      "<p>see /Users/someone/Code/golpo/docs/x.md</p>\n<p>file:///tmp/x</p>\n<p>C:\\Users\\me\\x</p>\n",
    );
    expect(
      problems().filter((p) => p.includes("leaks a local path")),
    ).toHaveLength(3);
  });

  it("fails without .nojekyll or index.html, and when a page is missing", () => {
    rmSync(join(site, ".nojekyll"));
    rmSync(join(site, "index.html"));
    rmSync(join(site, "guides/texts.html"));
    const found = problems();
    expect(found.some((p) => p.startsWith(".nojekyll"))).toBe(true);
    expect(found.some((p) => p.startsWith("index.html: missing"))).toBe(true);
    expect(
      found.some((p) =>
        p.includes("guides/texts.html: page of docs/plugins/ missing"),
      ),
    ).toBe(true);
  });

  it("fails when the docs start page does not link to a page", () => {
    const start = readFileSync(join(site, "README.html"), "utf8").replace(
      /href="guides\/troubleshooting\.html[^"]*"/g,
      'href="#content"',
    );
    writeFileSync(join(site, "README.html"), start);
    expect(
      problems().some((p) =>
        p.includes(
          "README.html: the docs start page does not link to guides/troubleshooting.html",
        ),
      ),
    ).toBe(true);
  });

  it("fails on an internal ticket id and on internal wording, also when it is entity-escaped", () => {
    appendFileSync(
      join(site, "guides/source.html"),
      "<p>done in REF-999</p>\n<p>(spec: &quot;Texts guide&quot;)</p>\n",
    );
    const found = problems().filter((p) => p.startsWith("guides/source.html:"));
    expect(found).toHaveLength(2);
    expect(found[0]).toContain('"REF-999" is an internal ticket id');
    expect(found[1]).toContain("internal specification");
  });

  it("writes the Markdown pages with every included file in place, for a reader without the repository", () => {
    const out = join(scratch, "sources");
    expect(writeExpandedPages(docs, out)).toEqual([]);
    expect(filesUnder(out)).toContain("LICENSE.md");
    expect(filesUnder(out)).not.toContain("publishing-the-sdk.md");
    const search = readFileSync(join(out, "guides/search.md"), "utf8");
    expect(search).toContain("export default definePlugin(");
    expect(search).not.toMatch(/^<!-- include:/m);
  });

  it("reads quoted, entity-escaped addresses", () => {
    expect(
      addressesOf(
        "<a href=\"a.html?x=1&amp;y=2#z\">t</a> <img src='i.png'>",
      ).map((a) => a.value),
    ).toEqual(["a.html?x=1&y=2#z", "i.png"]);
  });
});
