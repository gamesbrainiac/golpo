// The docs-match-types check (src/docs/match-types.ts, `npm run check:docs-match-types`): one failing fixture that names a
// command, a flag and a host member that do not exist, and the real README and walkthrough, which must pass.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { matchProblems, readDocs, readKnownNames } from '../src/docs/match-types.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const known = readKnownNames(packageRoot);

const FAILING = [
  '# Fixture',
  '',
  '```sh',
  'golpo-plugin publish org.example.books',
  'golpo-plugin pack --sign --nope',
  '```',
  '',
  'The plugin calls `host.fetchh(url)` and `host.auth.callbackUrl`.',
  '',
  'Plain prose may say golpo-plugin publish or host.nothing without a code span, and `npm run x -- --check` is npm.',
].join('\n');

describe('the docs-match-types check', () => {
  it('reports each name that does not exist, with its line', () => {
    expect(matchProblems([{ label: 'fixture.md', text: FAILING }], known)).toEqual([
      'fixture.md:4: golpo-plugin publish is not a command in src/cli.ts',
      'fixture.md:5: --nope is not an option in the CLI source',
      'fixture.md:8: host.fetchh is not a member of host in types/host.d.ts',
    ]);
  });

  it("leaves npx's own options alone and still checks the ones after golpo-plugin", () => {
    const text = '```sh\nnpx --yes --package @golpoaudio/plugin-sdk golpo-plugin init books --nope\n```';
    expect(matchProblems([{ label: 'fixture.md', text }], known)).toEqual(['fixture.md:2: --nope is not an option in the CLI source']);
  });

  it('passes the real SDK README and walkthrough', () => {
    expect(matchProblems(readDocs(packageRoot), known)).toEqual([]);
  });
});
