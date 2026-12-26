// Where a deflate stream ends. `inflateRawSync` ignores bytes after the end of the stream and, for a
// stream whose last byte is missing, may still give every byte, so the reader compares the bytes the
// inflater consumed with the entry's declared compressed size. The app's reader does the same
// (packages/golpo_plugin_host/lib/src/install/deflate_end.dart, test/install/deflate_end_test.dart).
import { createHash } from 'node:crypto';
import { deflateRawSync } from 'node:zlib';
import { describe, expect, it } from 'vitest';
import { readArchive } from '../src/package/archive.js';
import { buildTestZip, type TestZipEntry } from './support/zip-writer.js';

const bundle = Buffer.from('globalThis.plugin = { search() { return []; } };\n'.repeat(40));
const manifest = Buffer.from(
  JSON.stringify({
    id: 'org.example.catalog',
    name: 'Example Catalog',
    version: '1.2.0',
    author: { name: 'Example Author' },
    description: 'Searches the example catalogue.',
    apiVersion: '1.0',
    capabilities: ['search'],
    permissions: { network: ['catalog.example.org'], secureStorage: false },
    bundle: { file: 'plugin.js', sha256: createHash('sha256').update(bundle).digest('hex') },
  }),
);

const whole = deflateRawSync(bundle, { level: 9 });

function archiveWith(name: 'plugin.js' | 'manifest.json', compressed: Uint8Array): Buffer {
  const entries: TestZipEntry[] = [
    { name: 'manifest.json', data: manifest },
    { name: 'plugin.js', data: bundle },
  ];
  return buildTestZip(entries.map((e) => (e.name === name ? { ...e, compressed } : e)));
}

function refusal(archive: Buffer): { code: string; field?: string; detail?: string } {
  const read = readArchive(archive);
  expect(read.ok).toBe(false);
  if (read.ok) throw new Error('accepted');
  return read.error;
}

describe('the end of a deflate stream', () => {
  it('accepts a stream that ends exactly at the declared compressed size', () => {
    expect(readArchive(archiveWith('plugin.js', whole)).ok).toBe(true);
  });

  it('refuses bytes left over after the stream', () => {
    for (const extra of [Buffer.from([0]), Buffer.from('trailing bytes'), Buffer.alloc(300, 7)]) {
      const error = refusal(archiveWith('plugin.js', Buffer.concat([whole, extra])));
      expect(error.code).toBe('package.unreadable');
      expect(error.field).toBe('plugin.js');
      expect(error.detail).toBe(`plugin.js has ${extra.length} bytes after its deflate stream`);
    }
  });

  it('refuses a stream whose last byte is cut off, although every byte of the entry comes out', () => {
    const cut = whole.subarray(0, whole.length - 1);
    const error = refusal(archiveWith('plugin.js', cut));
    expect(error.code).toBe('package.unreadable');
    expect(error.field).toBe('plugin.js');
    expect(error.detail).toBe('plugin.js has a deflate stream that does not end');
  });

  it('refuses a stream cut at every length', () => {
    for (let n = 1; n < whole.length; n++) {
      const error = refusal(archiveWith('plugin.js', whole.subarray(0, n)));
      expect(error.code, `cut at ${n}`).toBe('package.unreadable');
      expect(error.field, `cut at ${n}`).toBe('plugin.js');
    }
  });

  it('refuses an empty file with no deflate stream at all', () => {
    const error = refusal(archiveWith('plugin.js', Buffer.alloc(0)));
    expect(error.code).toBe('package.unreadable');
    expect(error.field).toBe('plugin.js');
  });

  it('applies the same rule to the manifest', () => {
    const stream = deflateRawSync(manifest, { level: 9 });
    expect(readArchive(archiveWith('manifest.json', stream)).ok).toBe(true);
    const over = refusal(archiveWith('manifest.json', Buffer.concat([stream, Buffer.from([0])])));
    expect(over.code).toBe('package.unreadable');
    expect(over.field).toBe('manifest.json');
    const cut = refusal(archiveWith('manifest.json', stream.subarray(0, stream.length - 1)));
    expect(cut.code).toBe('package.unreadable');
    expect(cut.field).toBe('manifest.json');
  });

  it('keeps the order of the limits: a stream past its declared size is still too large', () => {
    const error = refusal(archiveWith('plugin.js', Buffer.concat([deflateRawSync(Buffer.alloc(bundle.length + 100, 0x20)), Buffer.from([0])])));
    expect(error.code).toBe('package.too-large');
  });
});
