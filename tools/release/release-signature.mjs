// The signatures of a release (add-open-distribution task 4.4, design D5): SHA256SUMS.sig and provenance.json.sig, made
// with the owner's ed25519 release signing key.
//
// FORMAT: an SSH signature ("SSHSIG", what `ssh-keygen -Y sign` writes), because the one tool that can check ed25519 and
// is on every Mac and nearly every Linux is ssh-keygen: the `openssl` of macOS (LibreSSL) has no ed25519. What is signed is
// not the bare file but `SSHSIG | namespace | hash name | SHA-512 of the file`, and the namespace names the product, the
// tag and the file (`golpo-open/v1.4.0/SHA256SUMS`). So a signature of one file never passes for another file, and one of
// an older release never passes for a newer one: the person who checks types the version they expect.
//
// THE PUBLIC KEY: tools/release/golpo-release.pub, one line in the form of an ssh-keygen "allowed signers" file, so it can be
// given to `ssh-keygen -Y verify -f` as it is. The owner creates it with the key; every release carries a copy.
import { createHash, createPublicKey, sign as cryptoSign, verify as cryptoVerify } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

export const PUBLIC_KEY_NAME = 'golpo-release.pub';
/** The published key, committed by the owner when the signing key exists; relative to the repository. */
export const PUBLIC_KEY_FILE = `tools/release/${PUBLIC_KEY_NAME}`;
/** Who signs, the first word of the public key line and ssh-keygen's `-I`. */
export const SIGNER = 'golpo-release';
/** Where a stranger finds the published key: the code repository, not the release that is being checked. */
export const PUBLIC_KEY_URL = `https://github.com/gamesbrainiac/golpo/blob/main/${PUBLIC_KEY_FILE}`;
export const PROVENANCE_NAME = 'provenance.json';
/** The two files that are signed; everything else is covered through SHA256SUMS. */
export const SIGNED_FILES = Object.freeze(['SHA256SUMS', PROVENANCE_NAME]);
export const signatureName = (file) => `${file}.sig`;
export const namespaceOf = (tag, file) => `golpo-open/${tag}/${file}`;

/** The command a stranger types in the folder of the downloads (OpenSSH 8.1 or newer, on macOS and Linux). */
export const verifyCommand = (tag, file) => `ssh-keygen -Y verify -f ${PUBLIC_KEY_NAME} -I ${SIGNER} -n ${namespaceOf(tag, file)} -s ${signatureName(file)} < ${file}`;

const KEY_TYPE = 'ssh-ed25519';
const HASH = 'sha512';
const MAGIC = Buffer.from('SSHSIG');
const LABEL = 'SSH SIGNATURE';

const uint32 = (n) => {
  const b = Buffer.alloc(4);
  b.writeUInt32BE(n);
  return b;
};
const field = (value) => Buffer.concat([uint32(Buffer.byteLength(value)), Buffer.from(value)]);

/** The raw 32 bytes of a public or private ed25519 KeyObject. */
export const rawPublicKey = (key) => Buffer.from((key.type === 'private' ? createPublicKey(key) : key).export({ format: 'jwk' }).x, 'base64url');
const keyBlob = (raw) => Buffer.concat([field(KEY_TYPE), field(raw)]);

/** `SHA256:...`, the way ssh-keygen names a key. */
export const keyFingerprint = (raw) => `SHA256:${createHash('sha256').update(keyBlob(raw)).digest('base64').replace(/=+$/, '')}`;

/** The line of the public key file. */
export const publicKeyLine = (raw) => `${SIGNER} ${KEY_TYPE} ${keyBlob(raw).toString('base64')}\n`;

/** Reads the text of a public key file: { raw } or { problem }. Lines that begin with `#` are comments. */
export function parsePublicKey(text) {
  if (/test[ _.-]*only/i.test(text)) return { problem: 'is marked TEST ONLY; it never stands for a release' };
  const lines = text.split('\n').filter((l) => l.trim() && !l.startsWith('#'));
  if (lines.length === 0) return { problem: 'is empty' };
  const raw = Buffer.from(lines[0].split(' ')[2] ?? '', 'base64').subarray(-32);
  if (lines.length !== 1 || raw.length !== 32 || `${lines[0]}\n` !== publicKeyLine(raw)) return { problem: `does not hold exactly one line "${SIGNER} ${KEY_TYPE} <key>"` };
  return { raw };
}

/** The published key of the repository `root`: { raw, text } or { problem } (a sentence that begins with the file's name). */
export function readPublishedKey(root) {
  const file = join(root, PUBLIC_KEY_FILE);
  if (!existsSync(file)) return { problem: `${PUBLIC_KEY_FILE} does not exist: publish the public half of the release signing key there first (docs/releasing.md); no release can be signed or verified without it` };
  const text = readFileSync(file, 'utf8');
  const { raw, problem } = parsePublicKey(text);
  return problem ? { problem: `${PUBLIC_KEY_FILE} ${problem}` } : { raw, text };
}

/** What the key signs for `data` under `namespace`. */
const signedBytes = (data, namespace) => Buffer.concat([MAGIC, field(namespace), field(''), field(HASH), field(createHash(HASH).update(data).digest())]);

const armoured = (raw, namespace, signature) => {
  const blob = Buffer.concat([MAGIC, uint32(1), field(keyBlob(raw)), field(namespace), field(''), field(HASH), field(Buffer.concat([field(KEY_TYPE), field(signature)]))]);
  return `-----BEGIN ${LABEL}-----\n${blob.toString('base64').match(/.{1,70}/g).join('\n')}\n-----END ${LABEL}-----\n`;
};

/** The text of `<file>.sig` for the bytes `data` of the signed file `file` of release `tag`. Deterministic, as ed25519 is. */
export function signFile({ data, tag, file, privateKey }) {
  const namespace = namespaceOf(tag, file);
  return armoured(rawPublicKey(privateKey), namespace, cryptoSign(null, signedBytes(data, namespace), privateKey));
}

/** The three facts of a signature text: { raw, namespace, signature }, or null when it is not one of ours, byte for byte. */
function parseSignature(text) {
  const blob = Buffer.from(text.split('\n').slice(1, -2).join(''), 'base64');
  let at = MAGIC.length + 4;
  const next = () => {
    const length = at + 4 <= blob.length ? blob.readUInt32BE(at) : 0;
    at += 4 + length;
    return blob.subarray(at - length, at);
  };
  const [key, namespace, , , signed] = [next(), next(), next(), next(), next()];
  const parsed = { raw: key.subarray(-32), namespace: namespace.toString('utf8'), signature: signed.subarray(-64) };
  // written again from what was read, it must be the same text: that checks every other byte
  return parsed.raw.length === 32 && parsed.signature.length === 64 && armoured(parsed.raw, parsed.namespace, parsed.signature) === text ? parsed : null;
}

/** Checks a signature text against the raw public key: null when it is good, otherwise what is wrong. */
export function signatureProblem({ data, tag, file, text, raw }) {
  const name = signatureName(file);
  const s = parseSignature(text);
  if (!s) return `${name}: not a signature of this format (damaged?)`;
  if (!s.raw.equals(raw)) return `${name}: made with another key (${keyFingerprint(s.raw)}), not the published one (${keyFingerprint(raw)})`;
  const namespace = namespaceOf(tag, file);
  if (s.namespace !== namespace) return `${name}: a signature for ${JSON.stringify(s.namespace)}, not for ${JSON.stringify(namespace)}`;
  const key = createPublicKey({ key: { kty: 'OKP', crv: 'Ed25519', x: raw.toString('base64url') }, format: 'jwk' });
  return cryptoVerify(null, signedBytes(data, namespace), key, s.signature) ? null : `${file}: changed after it was signed (${name} does not match it)`;
}
