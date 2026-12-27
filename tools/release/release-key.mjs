// Makes the file of the owner's release signing key (add-open-distribution task 4.18): `sign-release.sh new-key`. The file
// is what `sign-release.sh` opens and what any OpenSSL 3 opens too: an ed25519 key in an ENCRYPTED PKCS#8 PEM file.
//
// WHY THE ENCRYPTION IS WRITTEN OUT HERE: Node's own export of an encrypted key derives the file's key from the passphrase
// with PBKDF2 and 2048 rounds, which is weak today, and has no setting for it. So the container (PBES2 of RFC 8018, scrypt
// of RFC 7914) is put together here from Node's scrypt and AES-256-CBC. Nothing of the cryptography itself is ours, and
// the finished file is opened again by OpenSSL inside Node before the command says that there is a key.
//
// The open key is only ever in the memory of this process: it is encrypted there, and only the encrypted form is written,
// into a file that has mode 600 from the moment it exists.
import { createCipheriv, createPrivateKey, generateKeyPairSync, randomBytes, scryptSync } from 'node:crypto';
import { closeSync, fsyncSync, openSync, readFileSync, writeFileSync } from 'node:fs';
import { rawPublicKey } from './release-signature.mjs';
import { refuse } from './signing-command.mjs';

/**
 * 16 MB of memory and 16 passes over it, about half a second on a Mac for each guess. More memory (N = 2^15) is refused by
 * the OpenSSL that opens the file, whose limit is 32 MB and cannot be raised from Node; p makes up for it.
 */
export const SCRYPT = Object.freeze({ N: 16384, r: 8, p: 16 });

const LABEL = 'ENCRYPTED PRIVATE KEY';
const OID = Object.freeze({
  pbes2: Buffer.from('06092a864886f70d01050d', 'hex'), // 1.2.840.113549.1.5.13
  scrypt: Buffer.from('06092b06010401da47040b', 'hex'), // 1.3.6.1.4.1.11591.4.11
  aes256cbc: Buffer.from('060960864801650304012a', 'hex'), // 2.16.840.1.101.3.4.1.42
});

/** One DER value. Everything here is shorter than 65536 bytes. */
function der(tag, ...parts) {
  const body = Buffer.concat(parts);
  const n = body.length;
  return Buffer.concat([Buffer.from(n < 0x80 ? [tag, n] : n < 0x100 ? [tag, 0x81, n] : [tag, 0x82, n >> 8, n & 0xff]), body]);
}
const sequence = (...parts) => der(0x30, ...parts);
const octets = (bytes) => der(0x04, bytes);
/** A positive INTEGER: a leading zero byte keeps the first bit from meaning "negative". */
function integer(n) {
  const hex = n.toString(16);
  const bytes = Buffer.from(hex.length % 2 ? `0${hex}` : hex, 'hex');
  return der(0x02, bytes[0] & 0x80 ? Buffer.concat([Buffer.of(0), bytes]) : bytes);
}

/** The private KeyObject as the text of an encrypted PKCS#8 PEM file. */
export function encryptKey(privateKey, passphrase) {
  const { N, r, p } = SCRYPT;
  const [salt, iv] = [randomBytes(16), randomBytes(16)];
  const fileKey = scryptSync(passphrase, salt, 32, { N, r, p, maxmem: 64 * 1024 * 1024 });
  const open = privateKey.export({ type: 'pkcs8', format: 'der' });
  try {
    const cipher = createCipheriv('aes-256-cbc', fileKey, iv);
    const encrypted = Buffer.concat([cipher.update(open), cipher.final()]);
    const kdf = sequence(OID.scrypt, sequence(octets(salt), integer(N), integer(r), integer(p)));
    const file = sequence(sequence(OID.pbes2, sequence(kdf, sequence(OID.aes256cbc, octets(iv)))), octets(encrypted));
    return `-----BEGIN ${LABEL}-----\n${file.toString('base64').match(/.{1,64}/g).join('\n')}\n-----END ${LABEL}-----\n`;
  } finally {
    open.fill(0);
    fileKey.fill(0);
  }
}

/**
 * Makes a new key and writes it to `file`, which must not exist. `created()` is called as soon as the file exists: until
 * this function returns, the caller removes it when anything fails. `what` is the first word of the remark that says which
 * key it is. Returns the raw public half.
 */
export function writeNewKey({ file, name, passphrase, created, what = 'Golpo release signing key' }) {
  const { privateKey } = generateKeyPairSync('ed25519');
  // the line before the PEM block says what the file is; OpenSSL skips it
  const text = `${what}: ${name}\n${encryptKey(privateKey, passphrase)}`;
  let fd;
  try {
    fd = openSync(file, 'wx', 0o600); // x: never an existing file, nor one that a link points to
  } catch (e) {
    refuse(`the key file could not be made (${e.code})`);
  }
  created();
  writeFileSync(fd, text);
  fsyncSync(fd);
  closeSync(fd);
  const raw = rawPublicKey(privateKey);
  let read = null;
  try {
    read = rawPublicKey(createPrivateKey({ key: readFileSync(file), format: 'pem', passphrase }));
  } catch {
    // reported below, without the text of the error
  }
  if (!read?.equals(raw)) refuse('the new key file does not open with its passphrase');
  return raw;
}
