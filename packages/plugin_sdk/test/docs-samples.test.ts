import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { runDocsTestCli } from '../src/docs/samples-cli.js';
import { checkSamples } from '../src/docs/samples-check.js';
import { parseInfo } from '../src/docs/samples-info.js';

const here = dirname(fileURLToPath(import.meta.url));
const realDocs = resolve(here, '../../../docs/plugins');

// Each case compiles real TypeScript and runs the real engine: allow for a loaded machine.
const SLOW = 120_000;

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-samples-'));
});

afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

function write(path: string, text: string): void {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
}

/** A page with front matter: the body starts at line 6 of the file. */
function page(body: string): string {
  return `---\ntitle: Test page\ntargets: "1.0"\n---\n\n${body}`;
}

/** The docs folder of a repository in a temporary folder; `files` are written from the repository root. */
function repo(pages: Record<string, string>, files: Record<string, string> = {}): string {
  const docs = join(scratch, 'docs', 'plugins');
  const withIndex = 'README.md' in pages ? pages : { 'README.md': page('# Index\n'), ...pages };
  for (const [path, text] of Object.entries(withIndex)) write(join(docs, path), text);
  for (const [path, text] of Object.entries(files)) write(join(scratch, path), text);
  return docs;
}

const fence = (info: string, code: string): string => `\`\`\`${info}\n${code}\n\`\`\`\n`;

/** Problems of the pages named in `only` (all pages when empty). */
async function problems(docs: string, ...only: string[]): Promise<readonly string[]> {
  return (await checkSamples({ docsDir: docs, pages: only })).problems;
}

const ADD = 'export function add(a: number, b: number): number {\n  return a + b;\n}';

const TITLE_FIXTURE = JSON.stringify({
  format: 1,
  fixtures: [{ request: { method: 'GET', url: 'https://api.example.org/books/b1' }, response: { status: 200, body: { json: { title: 'Dracula' } } } }],
});

const TITLE_SAMPLE = [
  'export async function title(id: string): Promise<string> {',
  '  const response = await host.fetch(`https://api.example.org/books/${id}`, { responseType: "json" });',
  '  return (response.body as { title: string }).title;',
  '}',
].join('\n');

describe('the info string', () => {
  it('reads the language, the mark and the attributes', () => {
    const info = parseInfo('ts run entry=search network=a.example.org,b.example.org preamble="../x y/p.ts"');
    expect(info.checked).toBe('ts');
    expect(info.mark).toBe('run');
    expect(info.errors).toEqual([]);
    expect(Object.fromEntries(info.attrs)).toEqual({ entry: 'search', network: 'a.example.org,b.example.org', preamble: '../x y/p.ts' });
  });

  it('treats typescript and javascript as spellings of ts and js', () => {
    expect(parseInfo('typescript typecheck').checked).toBe('ts');
    expect(parseInfo('javascript typecheck').checked).toBe('js');
  });

  it('reports an unmarked block, an unknown mark, an unknown or repeated attribute and a stray word', () => {
    expect(parseInfo('ts').errors[0]).toMatch(/unmarked ts code block/);
    expect(parseInfo('ts runn').errors[0]).toMatch(/unknown sample mark "runn"/);
    expect(parseInfo('ts typecheck entry=x').errors[0]).toMatch(/unknown attribute "entry" for a typecheck sample/);
    expect(parseInfo('ts illustrative network=a.example.org').errors[0]).toMatch(/takes no attributes/);
    expect(parseInfo('ts run entry=a entry=b').errors[0]).toMatch(/given twice/);
    expect(parseInfo('ts run extra').errors[0]).toMatch(/unexpected "extra"/);
    expect(parseInfo('ts run entry=').errors[0]).toMatch(/needs a value/);
    expect(parseInfo('ts run entry="a').errors[0]).toMatch(/quote/);
  });

  it('leaves other languages alone', () => {
    for (const info of ['', 'json', 'sh run', 'text output', 'md illustrative', 'TS']) expect(parseInfo(info).errors, info).toEqual([]);
  });
});

describe('passing samples', () => {
  it(
    'accepts a run sample, a typecheck sample and an illustrative sample, and counts them',
    async () => {
      const docs = repo({
        'guides/ok.md': page(
          [
            '# Samples',
            '',
            fence('ts run entry=add', ADD),
            fence('json input', '[2, 3]'),
            fence('json output', '5'),
            fence('ts typecheck', 'const answer: number = 42;\nexport { answer };'),
            fence('ts illustrative', 'const query = { text: "dracula" };'),
          ].join('\n'),
        ),
      });
      const result = await checkSamples({ docsDir: docs, verbose: true });
      expect(result.problems).toEqual([]);
      expect(result.ok).toBe(true);
      expect(result.counts).toEqual({ run: 1, typecheck: 1, illustrative: 1, pages: 2 });
      expect(result.passed).toEqual(['guides/ok.md:8: ts run ok', 'guides/ok.md:22: ts typecheck ok']);
    },
    SLOW,
  );

  it(
    'compiles samples that declare the same name, each as a module of its own',
    async () => {
      const docs = repo({ 'a.md': page(`${fence('ts typecheck', 'const x = 1;')}\n${fence('ts typecheck', 'const x = "two";')}`) });
      expect(await problems(docs)).toEqual([]);
    },
    SLOW,
  );

  it(
    'compiles against the SDK types, with host members only where the manifest grants them',
    async () => {
      const code = 'const response = host.fetch("https://api.example.org/a");\nvoid response;';
      const docs = repo({
        'granted.md': page(fence('ts typecheck network=api.example.org', code)),
        'denied.md': page(fence('ts typecheck', code)),
      });
      const found = await problems(docs);
      expect(found).toHaveLength(1);
      expect(found[0]).toMatch(/^denied\.md:7: TS\d+: /);
    },
    SLOW,
  );

  it(
    'runs a sample on the harness with the fixtures the page names',
    async () => {
      const docs = repo(
        {
          'guides/net.md': page(
            [
              fence('ts run entry=title network=api.example.org fixtures=../fixtures/title', TITLE_SAMPLE),
              fence('json input', '["b1"]'),
              fence('json output', '"Dracula"'),
            ].join('\n'),
          ),
        },
        { 'docs/plugins/fixtures/title/books.json': TITLE_FIXTURE },
      );
      expect(await problems(docs)).toEqual([]);
    },
    SLOW,
  );

  it(
    'checks a documented failure by its code and reason',
    async () => {
      const code = 'export async function acquire(): Promise<never> {\n  throw new host.PluginError("not-entitled", "No credits", { reason: "not-found" });\n}';
      const docs = repo({
        'e.md': page([fence('ts run entry=acquire', code), fence('json error', '{ "code": "not-entitled", "reason": "not-found" }')].join('\n')),
      });
      expect(await problems(docs)).toEqual([]);
    },
    SLOW,
  );

  it('does not flag json, sh and text blocks, and counts none of them', async () => {
    const docs = repo({
      'g.md': page(
        [fence('json', '{ "a": 1 }'), fence('sh run', 'npm test'), fence('text output', 'ok'), fence('', 'plain'), fence('md illustrative', '# Title')].join('\n'),
      ),
    });
    const result = await checkSamples({ docsDir: docs });
    expect(result.problems).toEqual([]);
    expect(result.counts).toEqual({ run: 0, typecheck: 0, illustrative: 0, pages: 2 });
  });

  it('reads a preamble that supplies context for a fragment, without moving the reported lines', async () => {
    const docs = repo(
      { 'p.md': page(fence('ts typecheck preamble=_pre/context.ts', 'const n: number = "x";\nvoid base;')) },
      { 'docs/plugins/_pre/context.ts': 'declare const base: number;\n// two lines of preamble\n' },
    );
    expect(await problems(docs)).toEqual([expect.stringMatching(/^p\.md:7: TS2322: /)]);
  }, SLOW);
});

describe('broken samples', () => {
  it(
    'names the page line of a type error, through blank lines and comments',
    async () => {
      const body = ['# T', '', '```ts typecheck', 'const fine = 1;', '', '// a comment', '', "const answer: number = 'not a number';", 'void fine;', '```', ''].join('\n');
      const found = await problems(repo({ 'guides/broken.md': page(body) }));
      expect(found).toHaveLength(1);
      // The fence is on line 8 of the file (5 front matter lines, "# T", blank); the bad line is the 5th code line.
      expect(found[0]).toMatch(/^guides\/broken\.md:13: TS2322: Type 'string' is not assignable to type 'number'/);
    },
    SLOW,
  );

  it(
    'maps a type error through a preamble to the sample line, and names an error in the preamble',
    async () => {
      const docs = repo(
        {
          'a.md': page(fence('ts typecheck preamble=_pre.ts', 'let first = 1;\nconst oops: string = first;')),
          'b.md': page(fence('ts typecheck preamble=_bad.ts', 'void 1;')),
        },
        { 'docs/plugins/_pre.ts': 'export {};\nexport {};\nexport {};', 'docs/plugins/_bad.ts': 'const broken: number = "no";' },
      );
      const found = await problems(docs);
      expect(found[0]).toMatch(/^a\.md:8: TS2322: /);
      expect(found[1]).toMatch(/^b\.md:6: TS2322: .*in the preamble _bad\.ts:1/);
    },
    SLOW,
  );

  it(
    'fails a run sample whose output differs, printing the expected and the actual result and where',
    async () => {
      const docs = repo({ 'w.md': page([fence('ts run entry=add', ADD), fence('json input', '[2, 3]'), fence('json output', '6')].join('\n')) });
      const found = await problems(docs);
      expect(found).toHaveLength(1);
      expect(found[0]).toMatch(/^w\.md:16: expected the output 6 but got 5 \(sample at w\.md:6\)$/);
    },
    SLOW,
  );

  it(
    'fails a run sample that throws a string, and one that throws another error code',
    async () => {
      const docs = repo({
        's.md': page(
          [
            fence('ts run entry=bad', 'export function bad(): never {\n  throw "oops";\n}'),
            fence('json error', '{ "code": "not-entitled" }'),
          ].join('\n'),
        ),
      });
      const found = await problems(docs);
      expect(found).toHaveLength(1);
      expect(found[0]).toMatch(/^s\.md:\d+: expected the error \{"code":"not-entitled"\} but got \{"code":"plugin-fault","reason":"exception"\}/);
    },
    SLOW,
  );

  it(
    'fails a run sample that needs a fixture the page does not provide',
    async () => {
      const docs = repo(
        {
          'm.md': page(
            [
              fence('ts run entry=title network=api.example.org fixtures=fixtures-empty', TITLE_SAMPLE),
              fence('json input', '["b1"]'),
              fence('json output', '"Dracula"'),
            ].join('\n'),
          ),
        },
        { 'docs/plugins/fixtures-empty/none.json': JSON.stringify({ format: 1, fixtures: [] }) },
      );
      const found = await problems(docs);
      expect(found.some((p) => /^m\.md:6: the sample made a request no fixture answers/.test(p))).toBe(true);
    },
    SLOW,
  );

  it(
    'fails a run sample whose entry point does not exist',
    async () => {
      const docs = repo({ 'x.md': page([fence('ts run entry=nope', ADD), fence('json output', '5')].join('\n')) });
      expect(await problems(docs)).toEqual(['x.md:6: the sample does not export the entry point "nope" (unknown entry point)']);
    },
    SLOW,
  );

  it(
    'does not run a sample that does not compile',
    async () => {
      const docs = repo({ 'c.md': page([fence('ts run entry=add', 'export function add(a: number): number {\n  return a + "x";\n}'), fence('json output', '5')].join('\n')) });
      const found = await problems(docs);
      expect(found).toHaveLength(1);
      expect(found[0]).toMatch(/^c\.md:8: TS2322/);
    },
    SLOW,
  );

  it(
    'stops a sample that never ends at the harness limit',
    async () => {
      const code = 'export function spin(): number {\n  for (;;) {\n    // never returns\n  }\n}';
      const docs = repo({ 'spin.md': page([fence('ts run entry=spin', code), fence('json output', '1')].join('\n')) });
      const found = await problems(docs);
      expect(found).toHaveLength(1);
      expect(found[0]).toMatch(/^spin\.md:\d+: expected the output 1 but the call failed with .*plugin-fault/);
    },
    SLOW,
  );

  it(
    'reports a bundler problem at the sample line',
    async () => {
      const docs = repo({
        'b.md': page([fence('ts run entry=f', 'import { readFileSync } from "node:fs";\nexport function f(): number {\n  return readFileSync.length;\n}'), fence('json output', '1')].join('\n')),
      });
      const found = await problems(docs);
      expect(found.some((p) => /^b\.md:7: /.test(p))).toBe(true);
    },
    SLOW,
  );
});

describe('the marks', () => {
  it('fails an unmarked block naming the page and the fence line', async () => {
    const docs = repo({ 'guides/unmarked.md': page('# U\n\n```ts\nexport const unmarked = 1;\n```\n') });
    expect(await problems(docs, 'guides/unmarked')).toEqual([
      'guides/unmarked.md:8: unmarked ts code block: add a mark after the language (ts run, ts typecheck, ts illustrative)',
    ]);
  });

  it('fails every unmarked spelling, an unknown mark and malformed attributes', async () => {
    const docs = repo({
      'm.md': page(
        [fence('js', 'a();'), fence('typescript', 'b();'), fence('ts compile', 'c();'), fence('ts run', 'd();'), fence('ts typecheck network=Bad_Host', 'e();')].join('\n'),
      ),
    });
    const found = await problems(docs);
    expect(found).toEqual([
      expect.stringMatching(/^m\.md:6: unmarked js code block/),
      expect.stringMatching(/^m\.md:10: unmarked typescript code block/),
      expect.stringMatching(/^m\.md:14: unknown sample mark "compile"/),
      expect.stringMatching(/^m\.md:18: a run sample must state its result/),
      expect.stringMatching(/^m\.md:18: a run sample needs entry=/),
      expect.stringMatching(/^m\.md:22: network "Bad_Host" is not a host name/),
    ]);
  });

  it('does not let an illustrative sample hold plugin code', async () => {
    const docs = repo({
      'i.md': page(
        [
          fence('ts illustrative', 'import { definePlugin } from "@golpoaudio/plugin-sdk";'),
          fence('ts illustrative', 'const r = host.log.info("x");'),
          fence('ts illustrative', '// definePlugin is mentioned in a comment only\nconst query = 1;'),
        ].join('\n'),
      ),
    });
    expect(await problems(docs)).toEqual([
      expect.stringMatching(/^i\.md:6: an illustrative sample must not contain plugin code \(found an import of the SDK\)/),
      expect.stringMatching(/^i\.md:10: an illustrative sample must not contain plugin code \(found the host object\)/),
    ]);
  });

  it('wants a result for every run sample and places json blocks only after one', async () => {
    const docs = repo({
      'j.md': page(
        [
          fence('json output', '1'),
          fence('ts run entry=add', ADD),
          fence('json input', '{ "not": "an array" }'),
          fence('json output', 'not json'),
        ].join('\n'),
      ),
    });
    expect(await problems(docs)).toEqual([
      expect.stringMatching(/^j\.md:6: a json output block belongs right after a ts run sample/),
      expect.stringMatching(/^j\.md:16: the json input block must be a JSON array/),
      expect.stringMatching(/^j\.md:20: the json output block is not valid JSON/),
    ]);
  });

  it('refuses a path attribute that is missing or leaves the repository', async () => {
    const docs = repo({
      'p.md': page(
        [fence('ts typecheck preamble=missing.ts', 'void 1;'), fence('ts typecheck preamble=../../../../../../etc/hosts', 'void 1;')].join('\n'),
      ),
    });
    expect(await problems(docs)).toEqual([
      expect.stringMatching(/^p\.md:6: preamble "missing\.ts" not found/),
      expect.stringMatching(/^p\.md:10: preamble "\.\.\/\.\.\/.*" escapes the repository root/),
    ]);
  });
});

describe('includes', () => {
  const SOURCE = '// The example file.\nexport const answer: number = "no";\n';

  it(
    'compiles an included file with its mark and points at the include line and the source file',
    async () => {
      const docs = repo(
        { 'guides/inc.md': page('# Inc\n\nText.\n\n<!-- include: ../examples/demo/index.ts typecheck -->\n') },
        { 'docs/plugins/examples/demo/index.ts': SOURCE },
      );
      expect(await problems(docs)).toEqual([expect.stringMatching(/^guides\/inc\.md:10: TS2322: .* \[examples\/demo\/index\.ts:2\]$/)]);
    },
    SLOW,
  );

  it(
    'passes an included file that is correct, and runs it',
    async () => {
      const docs = repo(
        { 'guides/inc.md': page('<!-- include: ../examples/demo/add.ts run entry=add -->\n\n```json input\n[1, 2]\n```\n\n```json output\n3\n```\n') },
        { 'docs/plugins/examples/demo/add.ts': `${ADD}\n` },
      );
      expect(await problems(docs)).toEqual([]);
    },
    SLOW,
  );

  it('fails an included code file that has no mark, at the include line', async () => {
    const docs = repo({ 'guides/inc.md': page('<!-- include: ../examples/demo/index.ts -->\n') }, { 'docs/plugins/examples/demo/index.ts': SOURCE });
    expect(await problems(docs)).toEqual([expect.stringMatching(/^guides\/inc\.md:6: unmarked ts code block/)]);
  });

  it(
    'checks the blocks of an included Markdown fragment and names the fragment and the page',
    async () => {
      const docs = repo({
        'guides/inc.md': page('<!-- include: _frag.md -->\n'),
        'guides/_frag.md': '# Fragment\n\n```ts typecheck\nconst n: number = "x";\n```\n\n```ts\nunmarked();\n```\n',
      });
      expect(await problems(docs)).toEqual([
        expect.stringMatching(/^guides\/_frag\.md:4: TS2322: .* \[page guides\/inc\.md\]$/),
        expect.stringMatching(/^guides\/_frag\.md:7: unmarked ts code block.* \(page guides\/inc\.md\)$/),
      ]);
    },
    SLOW,
  );

  it('reports a missing include as the docs build does', async () => {
    const docs = repo({ 'guides/inc.md': page('<!-- include: ../examples/none.ts typecheck -->\n') });
    expect(await problems(docs)).toEqual([expect.stringMatching(/^guides\/inc\.md:6: include "\.\.\/examples\/none\.ts" not found/)]);
  });

  it('refuses a mark on an included Markdown file', async () => {
    const docs = repo({ 'guides/inc.md': page('<!-- include: _frag.md typecheck -->\n'), 'guides/_frag.md': '# Fragment\n' });
    expect(await problems(docs)).toEqual([expect.stringMatching(/^guides\/inc\.md:6: include "_frag\.md" is a Markdown file: a sample mark only applies/)]);
  });
});

describe('order and filters', () => {
  it(
    'prints the same problems in the same order every time, sorted by page and line',
    async () => {
      const docs = repo({
        'z.md': page(fence('ts typecheck', 'const a: number = "z";')),
        'a.md': page(`${fence('ts', 'x();')}\n${fence('ts typecheck', 'const b: number = "a";')}`),
      });
      const first = await problems(docs);
      const second = await problems(docs);
      expect(second).toEqual(first);
      expect(first.map((p) => p.split(': ')[0])).toEqual(['a.md:6', 'a.md:11', 'z.md:7']);
    },
    SLOW,
  );

  it(
    'checks only the pages asked for, by page name, file name or folder',
    async () => {
      const docs = repo({
        'guides/a.md': page(fence('ts', 'x();')),
        'guides/b.md': page(fence('ts', 'y();')),
        'other.md': page(fence('ts', 'z();')),
      });
      expect((await problems(docs, 'guides/a')).map((p) => p.split(':')[0])).toEqual(['guides/a.md']);
      expect((await problems(docs, 'guides/b.md')).map((p) => p.split(':')[0])).toEqual(['guides/b.md']);
      expect((await problems(docs, 'guides')).map((p) => p.split(':')[0])).toEqual(['guides/a.md', 'guides/b.md']);
      expect((await checkSamples({ docsDir: docs, pages: ['nope'] })).unmatched).toEqual(['nope']);
    },
    SLOW,
  );
});

describe('the command line', () => {
  async function cli(args: string[]): Promise<{ code: number; out: string; err: string }> {
    let out = '';
    let err = '';
    const code = await runDocsTestCli(args, { docs: realDocs }, (t) => (out += t), (t) => (err += t));
    return { code, out, err };
  }

  it(
    'exits 0 and prints the counts when every sample passes',
    async () => {
      const docs = repo({ 'ok.md': page(`${fence('ts typecheck', 'export const n: number = 1;')}\n${fence('ts illustrative', 'const q = 1;')}`) });
      const r = await cli(['--docs', docs, '--verbose']);
      expect(r.code).toBe(0);
      expect(r.out).toContain('ok.md:6: ts typecheck ok');
      expect(r.out).toContain('docs samples: 0 run, 1 typecheck, 1 illustrative in 2 pages: all good');
    },
    SLOW,
  );

  it(
    'exits 1 and prints page:line for a broken sample, with a filter',
    async () => {
      const docs = repo({ 'guides/broken.md': page(fence('ts typecheck', "const answer: number = 'x';")), 'guides/fine.md': page('# Fine\n') });
      const r = await cli([`--docs=${docs}`, 'guides/broken']);
      expect(r.code).toBe(1);
      expect(r.err).toMatch(/^guides\/broken\.md:7: TS2322/m);
      expect(r.err).toContain('1 problem(s)');
      expect((await cli(['--docs', docs, 'guides/fine'])).code).toBe(0);
    },
    SLOW,
  );

  it('exits 2 for bad arguments, a filter that matches nothing and a check that does not exist', async () => {
    const docs = repo({});
    expect((await cli(['--nope'])).code).toBe(2);
    expect((await cli(['--docs'])).code).toBe(2);
    expect((await cli(['--docs', docs, 'missing/page'])).code).toBe(2);
    const only = await cli(['--docs', docs, '--only', 'coverage']);
    expect(only.code).toBe(2);
    expect(only.err).toContain('not available');
    expect((await cli(['--docs', docs, '--only', 'structure'])).code).toBe(0);
    expect((await cli(['--help'])).code).toBe(0);
  });

  it('accepts the real docs folder: it has no unmarked block and every marked sample passes', async () => {
    const r = await cli([]);
    expect(r.err).toBe('');
    expect(r.code).toBe(0);
    expect(r.out).toMatch(/docs samples: \d+ run, \d+ typecheck, \d+ illustrative/);
  }, SLOW);
});
