// A practice release for `make docs-check` (docs/installing-open.md): the release folder of the test fixture, made and
// signed with a throwaway key made at run time (real SHA256SUMS, SHA256SUMS.sig and golpo-release.pub; stand-in APKs).
// Prints the path of a fresh folder holding a copy of it, and nothing else on standard output; the caller removes it.
// Nothing here is a real key, a real certificate or a real release.
import { cpSync, mkdtempSync, realpathSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createReadyFixture } from './provenance-fixture.mjs';

const f = createReadyFixture();
try {
  const signed = f.sign();
  if (signed.code !== 0) throw new Error(`signing the practice release failed:\n${signed.out}`);
  const out = mkdtempSync(join(realpathSync(tmpdir()), 'golpo-practice-release-'));
  cpSync(f.release, out, { recursive: true });
  process.stdout.write(`${out}\n`);
} finally {
  f.cleanup();
}
