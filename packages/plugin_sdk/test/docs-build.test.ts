import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { escapeHtml } from '../src/docs/escape.js';
import { runDocsBuildCli } from '../src/docs/cli.js';
import { buildDocs } from '../src/docs/site.js';

const here = dirname(fileURLToPath(import.meta.url));
const realDocs = resolve(here, '../../../docs/plugins');

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-test-'));
});

afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

function write(path: string, text: string): void {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
}

/**
 * A repository in a temporary folder. `pages` are written under docs/plugins; `files` are written at their paths
 * from the repository root. Returns the docs folder and the output folder (not yet created).
 */
function repo(pages: Record<string, string>, files: Record<string, string> = {}): { docs: string; out: string } {
  const docs = join(scratch, 'docs', 'plugins');
  const withIndex = 'README.md' in pages ? pages : { 'README.md': page('# Index\n'), ...pages };
  for (const [path, text] of Object.entries(withIndex)) write(join(docs, path), text);
  for (const [path, text] of Object.entries(files)) write(join(scratch, path), text);
  return { docs, out: join(scratch, 'out') };
}

/** A page with front matter. The body starts at line 6 of the file. */
function page(body: string, title = 'Test page'): string {
  return `---\ntitle: ${title}\ntargets: "1.0"\n---\n\n${body}`;
}

/** Every file under a folder, relative to it with posix separators, sorted (pages may sit in sub-folders). */
function filesUnder(dir: string, prefix = ''): string[] {
  return readdirSync(dir, { withFileTypes: true })
    .flatMap((entry) =>
      entry.isDirectory() ? filesUnder(join(dir, entry.name), `${prefix}${entry.name}/`) : [`${prefix}${entry.name}`],
    )
    .sort();
}

function html(out: string, name: string): string {
  return readFileSync(join(out, name), 'utf8');
}

describe('escapeHtml', () => {
  it('escapes markup, ampersands and both quote kinds', () => {
    expect(escapeHtml(`<script>alert("x") & 'y'</script>`)).toBe(
      '&lt;script&gt;alert(&quot;x&quot;) &amp; &#39;y&#39;&lt;/script&gt;',
    );
  });

  it('leaves plain text unchanged', () => {
    expect(escapeHtml('plain text 1.0')).toBe('plain text 1.0');
  });
});

describe('build of the repository docs', () => {
  it('builds docs/plugins into index.html and one HTML file per page', () => {
    const out = join(scratch, 'out');
    const result = buildDocs({ docsDir: realDocs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    expect(result.ok).toBe(true);
    expect(existsSync(join(out, 'index.html'))).toBe(true);
    expect(existsSync(join(out, 'README.html'))).toBe(true);
    expect(existsSync(join(out, 'STYLE.html'))).toBe(true);
    expect(html(out, 'index.html')).toContain('<!doctype html>');
    expect(html(out, 'index.html')).toContain('<title>Plugin author docs | Golpo plugin docs</title>');
  });

  it('writes no references to external resources and no script', () => {
    const out = join(scratch, 'out');
    buildDocs({ docsDir: realDocs, outDir: out });
    for (const name of filesUnder(out)) {
      // A link that a reader may follow (`<a href>`) loads nothing by itself; every other address must be local.
      const text = html(out, name).replace(/<a\s[^>]*>/gi, '<a>');
      expect(text, name).not.toMatch(/(src|href)\s*=\s*["']?(https?:)?\/\//i);
      expect(text, name).not.toMatch(/<script[\s>]/i);
      expect(text, name).not.toMatch(/@import|url\(\s*["']?https?:/i);
    }
  });

  it('gives the same bytes on two builds', () => {
    const first = join(scratch, 'first');
    const second = join(scratch, 'second');
    buildDocs({ docsDir: realDocs, outDir: first });
    buildDocs({ docsDir: realDocs, outDir: second });
    const names = filesUnder(first);
    expect(filesUnder(second)).toEqual(names);
    for (const name of names) expect(html(first, name), name).toBe(html(second, name));
  });
});

describe('Markdown conversion', () => {
  it('converts the supported features', () => {
    const { docs, out } = repo(
      {
        'README.md': page(
          [
            '# Features',
            '',
            '## Lists and *emphasis*',
            '',
            'Some **strong** text with `code` and a [link](./guides/other.md#top).',
            '',
            '- first',
            '  - nested',
            '- second',
            '',
            '1. one',
            '2. two',
            '',
            '> quoted',
            '',
            '---',
            '',
            '| a | b |',
            '| - | - |',
            '| 1 | 2 |',
            '',
            '```ts run',
            'const x = 1;',
            '```',
          ].join('\n'),
          'Features',
        ),
        'guides/other.md': page('# Other\n\n## Top\n', 'Other'),
      },
    );
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    const text = html(out, 'README.html');
    expect(text).toContain('<h1 id="features">Features</h1>');
    expect(text).toContain('<h2 id="lists-and-emphasis">Lists and <em>emphasis</em></h2>');
    expect(text).toContain('<strong>strong</strong>');
    expect(text).toContain('<code>code</code>');
    expect(text).toContain('href="guides/other.html#top"');
    expect(text).toContain('<ul>');
    expect(text).toContain('<ol>');
    expect(text).toContain('<blockquote>');
    expect(text).toContain('<hr>');
    expect(text).toContain('<div class="table-wrap" tabindex="0"><table>');
    expect(text).toContain('<pre tabindex="0"><code class="language-ts">const x = 1;</code></pre>');
  });

  it('gives repeated headings unique ids', () => {
    const { docs, out } = repo({ 'README.md': page('## Same\n\n## Same\n') });
    buildDocs({ docsDir: docs, outDir: out });
    const text = html(out, 'README.html');
    expect(text).toContain('id="same"');
    expect(text).toContain('id="same-1"');
  });

  it('converts an image with alt text and copies it into the output', () => {
    const { docs, out } = repo({
      'README.md': page('![A small diagram](img/flow.svg)\n'),
      'img/flow.svg': '<svg></svg>',
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    expect(html(out, 'README.html')).toContain('<img src="img/flow.svg" alt="A small diagram">');
    expect(readFileSync(join(out, 'img', 'flow.svg'), 'utf8')).toBe('<svg></svg>');
  });

  it('escapes markup and quotes in text, attributes and code', () => {
    const { docs, out } = repo({
      'README.md': page(
        [
          'Text with <script>alert("x")</script> and "quotes".',
          '',
          '`<b>"code"</b>`',
          '',
          '```text',
          '<script>"x"</script>',
          '```',
          '',
          '[a "quoted" link](https://example.com/?q=x&y=z)',
          '',
          '<div>raw html</div>',
        ].join('\n'),
      ),
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    const text = html(out, 'README.html');
    expect(text).not.toContain('<script>alert');
    expect(text).toContain('&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;');
    expect(text).toContain('<code>&lt;b&gt;&quot;code&quot;&lt;/b&gt;</code>');
    expect(text).toContain('&lt;script&gt;&quot;x&quot;&lt;/script&gt;');
    expect(text).toContain('href="https://example.com/?q=x&amp;y=z"');
    expect(text).toContain('&lt;div&gt;raw html&lt;/div&gt;');
    expect(text).not.toContain('<div>raw html');
  });

  it('refuses syntax it does not support, naming the line', () => {
    const { docs, out } = repo({ 'README.md': page('Intro\n\nThis is ~~gone~~ text.\n') });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.ok).toBe(false);
    expect(result.diagnostics).toEqual(['README.md:8: unsupported Markdown syntax: strikethrough']);
    expect(existsSync(out)).toBe(false);
  });

  it('refuses an image without alt text and an external image, naming the lines', () => {
    const { docs, out } = repo({
      'README.md': page('![](img/a.png)\n\n![remote](https://example.com/a.png)\n'),
      'img/a.png': 'png',
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([
      'README.md:6: image "img/a.png" has no alt text',
      'README.md:8: image "https://example.com/a.png" is external: the built pages load no external resources',
    ]);
    expect(existsSync(out)).toBe(false);
  });
});

describe('includes', () => {
  it('inserts a code file as a fenced block with its extension as the language', () => {
    const { docs, out } = repo(
      { 'guides/sample.md': page('# Sample\n\n<!-- include: ../examples/demo/src/index.ts -->\n') },
      { 'docs/plugins/examples/demo/src/index.ts': 'const s = "<b>";\n```\n' },
    );
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    expect(html(out, 'guides/sample.html')).toContain(
      '<pre tabindex="0"><code class="language-ts">const s = &quot;&lt;b&gt;&quot;;\n```</code></pre>',
    );
  });

  it('splices an included Markdown fragment in as Markdown', () => {
    const { docs, out } = repo({
      'guides/a.md': page('# A\n\n<!-- include: _part.md -->\n'),
      'guides/_part.md': '## Part\n\nInside the part.\n',
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    expect(html(out, 'guides/a.html')).toContain('<h2 id="part">Part</h2>');
    expect(existsSync(join(out, 'guides', '_part.html'))).toBe(false);
  });

  it('does not treat a directive inside a fenced block as an include', () => {
    const { docs, out } = repo({ 'README.md': page('```md illustrative\n<!-- include: missing.ts -->\n```\n') });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    expect(html(out, 'README.html')).toContain('&lt;!-- include: missing.ts --&gt;');
  });

  it('fails a missing include with page, line and path, and writes nothing', () => {
    const { docs, out } = repo({
      'guides/broken-include.md': page('# Broken include\n\n<!-- include: ../examples/missing/src/index.ts -->\n'),
      'README.md': page('# Fine\n'),
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.ok).toBe(false);
    expect(result.diagnostics).toHaveLength(1);
    expect(result.diagnostics[0]).toMatch(
      /^guides\/broken-include\.md:8: include "\.\.\/examples\/missing\/src\/index\.ts" not found: no file .*examples\/missing\/src\/index\.ts$/,
    );
    expect(existsSync(out)).toBe(false);
  });

  it('fails an include whose path escapes the repository root', () => {
    const { docs, out } = repo({ 'guides/escape.md': page('<!-- include: ../../../../../../../../etc/hosts -->\n') });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([
      'guides/escape.md:6: include "../../../../../../../../etc/hosts" escapes the repository root',
    ]);
    expect(existsSync(out)).toBe(false);
  });

  it('fails an include cycle between Markdown files', () => {
    const { docs, out } = repo({
      'guides/a.md': page('<!-- include: _b.md -->\n'),
      'guides/_b.md': '<!-- include: a.md -->\n',
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([
      'guides/_b.md:1: include "a.md" makes an include cycle: guides/a.md -> guides/_b.md -> guides/a.md',
    ]);
  });

  it('refuses a directive that is not alone on its line', () => {
    const { docs, out } = repo({ 'README.md': page('Text <!-- include: x.ts --> more\n') });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([
      'README.md:6: include directive must be alone on its line: <!-- include: path -->',
    ]);
  });
});

describe('front matter', () => {
  it('fails a page without front matter at line 1', () => {
    const { docs, out } = repo({ 'README.md': page('ok\n'), 'guides/none.md': '# No front matter\n' });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([
      'guides/none.md:1: missing front matter: the page must start with a "---" block that sets title and targets',
    ]);
  });

  it('fails a malformed, unknown or duplicate key with its line', () => {
    const text = '---\ntitle: Ok\ntargets: "1.0"\nbogus: x\nthis is not a pair\ntitle: Again\n---\n\n# Page\n';
    const { docs, out } = repo({ 'README.md': text });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([
      'README.md:4: unknown front matter key "bogus" (allowed: title, targets)',
      'README.md:5: malformed front matter line "this is not a pair" (expected key: value)',
      'README.md:6: duplicate front matter key "title"',
    ]);
  });

  it('fails a page without targets, and one whose targets is not a version', () => {
    const { docs, out } = repo({
      'README.md': '---\ntitle: Missing\n---\n\n# A\n',
      'guides/bad.md': '---\ntitle: Bad\ntargets: 1.0.2\n---\n\n# B\n',
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([
      'README.md:1: front matter must set targets (the host API version, such as "1.0")',
      'guides/bad.md:1: targets must be a host API version such as "1.0", not "1.0.2"',
    ]);
  });

  it('fails a front matter block that is never closed', () => {
    const { docs, out } = repo({ 'README.md': '---\ntitle: Open\ntargets: "1.0"\n\n# Never closed\n' });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual(['README.md:1: front matter is not closed by a "---" line']);
  });
});

describe('links', () => {
  it('rewrites links between pages to HTML files and keeps fragments', () => {
    const { docs, out } = repo({
      'README.md': page('See [the guide](guides/a.md#part) and [back](./README.md).\n'),
      'guides/a.md': page('Back to [the index](../README.md).\n\n## Part\n'),
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    expect(html(out, 'README.html')).toContain('href="guides/a.html#part"');
    expect(html(out, 'README.html')).toContain('href="README.html"');
    expect(html(out, 'guides/a.html')).toContain('href="../README.html"');
  });

  it('refuses a link to a missing page and a link to a file outside the docs', () => {
    const { docs, out } = repo({
      'README.md': page('[gone](guides/missing.md) and [source](../packages/x.ts)\n'),
    });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toHaveLength(2);
    expect(result.diagnostics[0]).toMatch(/^README\.md:6: link "guides\/missing\.md" points to a missing page/);
    expect(result.diagnostics[1]).toMatch(/^README\.md:6: link "\.\.\/packages\/x\.ts" points outside docs\/plugins/);
  });

  it('keeps links to external sites as links', () => {
    const { docs, out } = repo({ 'README.md': page('[site](https://example.com/docs)\n') });
    const result = buildDocs({ docsDir: docs, outDir: out });
    expect(result.diagnostics).toEqual([]);
    expect(html(out, 'README.html')).toContain('href="https://example.com/docs"');
  });
});

describe('the index page and the folder', () => {
  it('fails when README.md is missing', () => {
    const docs = join(scratch, 'docs', 'plugins');
    write(join(docs, 'guides', 'only.md'), page('# Only\n'));
    const result = buildDocs({ docsDir: docs, outDir: join(scratch, 'out') });
    expect(result.diagnostics).toEqual(['README.md:1: the index page README.md is missing']);
  });

  it('reports a missing docs folder', () => {
    const result = buildDocs({ docsDir: join(scratch, 'nope'), outDir: join(scratch, 'out') });
    expect(result.ok).toBe(false);
    expect(result.diagnostics[0]).toMatch(/^docs folder not found: /);
  });
});

describe('command line', () => {
  function cli(args: string[]): { code: number; out: string; err: string } {
    let out = '';
    let err = '';
    const code = runDocsBuildCli(
      args,
      { docs: join(scratch, 'docs', 'plugins'), out: join(scratch, 'out') },
      (text) => (out += text),
      (text) => (err += text),
    );
    return { code, out, err };
  }

  it('exits 0 and prints the page count when the build succeeds', () => {
    repo({ 'README.md': page('# Hello\n') });
    const result = cli([]);
    expect(result.code).toBe(0);
    expect(result.out).toMatch(/^built 1 pages into /);
    expect(existsSync(join(scratch, 'out', 'index.html'))).toBe(true);
  });

  it('exits 1 and prints every problem when the docs have errors', () => {
    repo({ 'README.md': page('<!-- include: nope.ts -->\n') });
    const result = cli(['--docs', join(scratch, 'docs', 'plugins'), '--out=' + join(scratch, 'out')]);
    expect(result.code).toBe(1);
    expect(result.err).toContain('README.md:6: include "nope.ts" not found');
    expect(result.err).toContain('docs build failed: 1 problem(s), no output written');
    expect(existsSync(join(scratch, 'out'))).toBe(false);
  });

  it('exits 2 on an unknown argument or a flag without a value', () => {
    expect(cli(['--bogus']).code).toBe(2);
    expect(cli(['--docs']).code).toBe(2);
  });

  it('prints usage and exits 0 for --help', () => {
    const result = cli(['--help']);
    expect(result.code).toBe(0);
    expect(result.out).toContain('npm run docs:build');
  });
});
