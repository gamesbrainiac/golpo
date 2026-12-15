// The mock host's `host.crypto` (board task PLG-314; plugin-host-api spec "Cryptographic helpers"): secure random
// bytes and SHA-256 with the app's rules, ported from
// packages/golpo_plugin_host/lib/src/services/plugin_crypto_service.dart and proven against it by the shared vectors
// (tools/plugin-fixtures/vectors/host-services.json `cryptoCases`, which the app runs through the real service).
//
// Bytes cross the bridge as standard base64 text with padding, as in `host.fetch`.
//
// - `crypto.randomBytes(length)`: `length` an integer from 1 to `maxCryptoRandomBytes`. The bytes come from Node's
//   CSPRNG (`node:crypto` randomBytes), never from the plugin's engine, unless the test supplies its own source
//   (`MockHostOptions.randomBytes`) to make a run deterministic. The plugin itself can never seed or read it.
// - `crypto.sha256(data)`: a string (hashed as UTF-8; a lone surrogate is refused) or exactly `{ base64 }` holding
//   canonical standard base64 (re-encoding must give the same text), at most `maxCryptoHashInputBytes` bytes, refused
//   from its length before hashing.
//
// Every refusal is `plugin-fault` reason `invalid-argument`. Nothing is written to the plugin's log.
import { createHash, randomBytes as nodeRandomBytes } from 'node:crypto';
import { getLimits, type Limits } from '../policy/limits.js';
import { HostCallRejection } from './engine.js';
import { hasLoneSurrogate, utf8Length } from './host-json.js';

/** A source of random bytes: exactly `length` of them. */
export type RandomBytesSource = (length: number) => Uint8Array;

/** The default source: Node's cryptographically secure generator. */
export const secureRandomBytes: RandomBytesSource = (length) => new Uint8Array(nodeRandomBytes(length));

type Handler = (args: readonly unknown[]) => unknown;

const invalid = (message: string): HostCallRejection =>
  new HostCallRejection({ code: 'plugin-fault', reason: 'invalid-argument', message });

function argsOf(member: string, args: readonly unknown[], count: number): readonly unknown[] {
  if (args.length !== count) throw invalid(`${member} takes ${count} argument${count === 1 ? '' : 's'}`);
  return args;
}

const isPlainObject = (v: unknown): v is Record<string, unknown> =>
  typeof v === 'object' && v !== null && !Array.isArray(v);

/** The bytes of `text` when it is canonical standard base64 with padding, else undefined. */
function canonicalBase64(text: string): Uint8Array | undefined {
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(text) || text.length % 4 !== 0) return undefined;
  const bytes = Buffer.from(text, 'base64');
  return bytes.toString('base64') === text ? new Uint8Array(bytes) : undefined;
}

/** `host.crypto` of one mock host. */
export class FakeCrypto {
  private readonly limits: Limits;
  private readonly source: RandomBytesSource;

  constructor(options: { readonly limits?: Limits; readonly randomBytes?: RandomBytesSource } = {}) {
    this.limits = options.limits ?? getLimits();
    this.source = options.randomBytes ?? secureRandomBytes;
  }

  /** The handlers of `crypto.randomBytes` and `crypto.sha256`. */
  readonly handlers: Readonly<Record<string, Handler>> = {
    'crypto.randomBytes': (args) => this.randomBytes(argsOf('crypto.randomBytes', args, 1)[0]),
    'crypto.sha256': (args) => this.sha256(argsOf('crypto.sha256', args, 1)[0]),
  };

  /** The standard base64 text of `length` random bytes. */
  randomBytes(length: unknown): string {
    const max = this.limits.crypto.maxCryptoRandomBytes;
    if (typeof length !== 'number' || !Number.isInteger(length) || length < 1 || length > max) {
      throw invalid(`the length must be an integer from 1 to ${max}`);
    }
    const bytes = this.source(length);
    if (!(bytes instanceof Uint8Array) || bytes.length !== length) {
      throw new Error(`the random source returned ${String((bytes as { length?: unknown } | null)?.length)} bytes, not ${length}`);
    }
    return Buffer.from(bytes).toString('base64');
  }

  /** The standard base64 text of the SHA-256 digest of a string (UTF-8) or `{ base64 }`. */
  sha256(data: unknown): string {
    return createHash('sha256').update(this.input(data)).digest('base64');
  }

  private input(data: unknown): Uint8Array {
    const max = this.limits.crypto.maxCryptoHashInputBytes;
    const tooLarge = (): HostCallRejection => invalid(`the data is over ${max} bytes`);
    if (typeof data === 'string') {
      // A UTF-16 code unit is at least one UTF-8 byte.
      if (data.length > max) throw tooLarge();
      if (hasLoneSurrogate(data)) throw invalid('the text has a lone surrogate and no UTF-8 form');
      if (utf8Length(data) > max) throw tooLarge();
      return new TextEncoder().encode(data);
    }
    if (isPlainObject(data)) {
      const b64 = data['base64'];
      if (Object.keys(data).length !== 1 || typeof b64 !== 'string') throw invalid('a bytes argument must be exactly {"base64": "..."}');
      if (b64.length > Math.floor((max + 2) / 3) * 4) throw tooLarge();
      const bytes = canonicalBase64(b64);
      if (bytes === undefined) throw invalid('the bytes are not canonical standard base64');
      if (bytes.length > max) throw tooLarge();
      return bytes;
    }
    throw invalid('the data must be a string or {"base64": "..."}');
  }
}
