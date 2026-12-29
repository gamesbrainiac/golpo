// Release-build guardrail for development trust (add-reference-plugins design D9 and its risk
// "Dev host mapping becomes a hole in release builds"; task 4.15).
//
// Scans RELEASE artefacts of either flavour (an APK or AAB, an IPA, a `.app` or `.xcarchive`
// directory, or any directory or zip of compiled outputs) and fails when one contains:
//   - the development hosts code path: its marker `golpo-dev-hosts-enabled-d9-4f2c81` (Dart
//     `devHostsMarker` in the AOT snapshot `libapp.so` / `App.framework/App`, Kotlin
//     `DEV_HOSTS_MARKER` of the debug source set in `classes*.dex`, Swift `devHostsMarker` inside
//     `#if DEBUG`) and the platform-channel keys only that path sends;
//   - a development host name (`mock-store.golpo.test`);
//   - the development CA: its subject name always, and, when the CA certificate is at hand
//     (`--ca FILE`, default `tools/mock-store/pki/ca.pem` when it exists), its DER bytes, its
//     base64 body and its SHA-256 fingerprint (hex, with or without colons);
//   - a debug-only network security configuration: the Android debug source set's
//     `debug-overrides`, its resource names, its `golpo_dev_ca` raw resource, cleartext permission,
//     or any `networkSecurityConfig` in the manifest (release builds have none at all); on iOS an
//     App Transport Security relaxation in an Info.plist;
//   - a debug Flutter kernel (`kernel_blob.bin`): the artefact is not a release build;
//   - the package file of a plugin that no finished version has (add-reference-plugins task 2.14): `<id>.golpo` of the fixed
//     rule (`neverReleasedPluginIds`, Project Gutenberg) or of the mock store's plugin, anywhere in the artefact. Only the
//     file NAME counts: the app's code holds the ids, because it holds the rule. This is so with either plugin key.
// Text is searched as UTF-8 (Dart one-byte strings, dex, Swift, plist) and UTF-16LE (Android
// binary XML string pools), in file contents and in file paths. Nested zips (bundled plugin
// packages, an IPA's payload) are opened too, in memory (see scanArtefact).
//
// The fixed release names librivox.org and archive.org are on the development name list only in
// fixtures mode; release builds contain them legitimately (bundled plugins), so they are not
// markers here: their exemption is the code path above, whose marker is.
//
// This is not the open-distribution artefact guard (`tools/release/guard/`, add-open-distribution
// task 1.11, open-only markers in store builds); that guard is separate and can run beside this one.
//
// usage: node tools/guardrails/no-dev-trust.mjs [--ca FILE | --no-ca] ARTEFACT...
// exit 0: every artefact clean; 1: a marker was found (each finding names artefact, file, marker);
// 2: usage error, a missing artefact, or an artefact holding no compiled app code.
import { createHash } from 'node:crypto';
import { existsSync, lstatSync, readFileSync, readdirSync } from 'node:fs';
import { basename, dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readZipBytes } from '../audit/zip.mjs';
import { MOCK_STORE, neverReleased, neverShippedFile } from '../release/first-party-packages.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const repoRoot = resolve(here, '..', '..');
export const defaultCaPath = join(repoRoot, 'tools', 'mock-store', 'pki', 'ca.pem');

/** The development hosts code-path marker (same value in Dart, Kotlin and Swift; a test keeps them in step). */
export const DEV_HOSTS_MARKER = 'golpo-dev-hosts-enabled-d9-4f2c81';
/** The mock store's development name (`devMockStoreHost` of golpo_plugin_host). */
export const DEV_MOCK_STORE_HOST = 'mock-store.golpo.test';
/** The subject common name `tools/mock-store/pki/gen.sh` gives the development CA. */
export const DEV_CA_SUBJECT = 'Golpo Development CA';

// Scopes: where a marker counts. `any`: every file. `android-res`: the manifest, resources.arsc (in
// an AAB resources.pb) and res/ of an Android artefact. `android-manifest`: AndroidManifest.xml only. `plist`: *.plist only
// (the Flutter engine itself names ATS keys, so they count only in an Info.plist).
const isAndroidRes = (p) => /(^|\/)(AndroidManifest\.xml|resources\.(arsc|pb))$/.test(p) || /(^|\/)res\//.test(p);
const SCOPES = {
  any: () => true,
  'android-res': isAndroidRes,
  'android-manifest': (p) => /(^|\/)AndroidManifest\.xml$/.test(p),
  plist: (p) => p.endsWith('.plist'),
};

/** The fixed markers. Each: id, the text searched, where it counts, and what it means. */
export const MARKERS = Object.freeze([
  { id: 'dev-hosts-code', text: DEV_HOSTS_MARKER, scope: 'any', what: 'development hosts code path (devHostsMarker / DEV_HOSTS_MARKER)' },
  { id: 'dev-host-names-key', text: 'devHostNames', scope: 'any', what: 'development hosts platform-channel key' },
  { id: 'dev-host-address-key', text: 'devHostAddress', scope: 'any', what: 'development hosts platform-channel key' },
  { id: 'dev-host-name', text: DEV_MOCK_STORE_HOST, scope: 'any', what: 'development host name' },
  { id: 'dev-ca-subject', text: DEV_CA_SUBJECT, scope: 'any', what: 'development CA subject name' },
  { id: 'dev-ca-resource', text: 'golpo_dev_ca', scope: 'any', what: 'development CA raw resource (Android debug)' },
  { id: 'nsc-debug-overrides', text: 'debug-overrides', scope: 'android-res', what: 'debug-only network security configuration (debug-overrides)' },
  { id: 'nsc-debug-resource', text: 'network_security_config_no_dev_ca', scope: 'android-res', what: 'debug-only network security configuration resource' },
  { id: 'nsc-cleartext', text: 'cleartextTrafficPermitted', scope: 'android-res', what: 'debug-only network security configuration (cleartext permitted)' },
  { id: 'nsc-manifest', text: 'networkSecurityConfig', scope: 'android-manifest', what: 'network security configuration in the manifest (release builds have none)' },
  { id: 'manifest-cleartext', text: 'usesCleartextTraffic', scope: 'android-manifest', what: 'cleartext traffic in the manifest' },
  { id: 'ats-arbitrary', text: 'NSAllowsArbitraryLoads', scope: 'plist', what: 'App Transport Security relaxation' },
  { id: 'ats-insecure-http', text: 'NSExceptionAllowsInsecureHTTPLoads', scope: 'plist', what: 'App Transport Security relaxation' },
  { id: 'ats-local', text: 'NSAllowsLocalNetworking', scope: 'plist', what: 'App Transport Security relaxation' },
]);

/** Markers of one development CA certificate (PEM text): DER, base64 body, fingerprints. */
export function caMarkers(pem) {
  const m = /-----BEGIN CERTIFICATE-----([A-Za-z0-9+/=\s]+?)-----END CERTIFICATE-----/.exec(pem);
  if (!m) throw new Error('no certificate in the development CA file');
  const body = m[1].replace(/\s/g, '');
  const der = Buffer.from(body, 'base64');
  const hex = createHash('sha256').update(der).digest('hex');
  const colon = hex.toUpperCase().match(/../g).join(':');
  const lines = body.match(/.{1,64}/g);
  const out = [
    { id: 'dev-ca-der', bytes: der, scope: 'any', what: 'development CA certificate (DER)' },
    { id: 'dev-ca-base64', text: body, scope: 'any', what: 'development CA certificate (base64 body)' },
    { id: 'dev-ca-sha256', text: hex, scope: 'any', what: 'development CA SHA-256 fingerprint' },
    { id: 'dev-ca-sha256', text: hex.toUpperCase(), scope: 'any', what: 'development CA SHA-256 fingerprint' },
    { id: 'dev-ca-sha256', text: colon, scope: 'any', what: 'development CA SHA-256 fingerprint' },
    { id: 'dev-ca-sha256', text: colon.toLowerCase(), scope: 'any', what: 'development CA SHA-256 fingerprint' },
  ];
  // A PEM copy, or the one-line define form (line breaks as spaces): a full 64-column line from the
  // middle of the body (the first lines are shared by many certificates' headers).
  if (lines.length > 2) out.push({ id: 'dev-ca-pem', text: lines[Math.floor(lines.length / 2)], scope: 'any', what: 'development CA certificate (PEM line)' });
  return out;
}

function needles(marker) {
  if (marker.bytes) return [marker.bytes];
  return [Buffer.from(marker.text, 'utf8'), Buffer.from(marker.text, 'utf16le')];
}

/** Compiled app code an artefact must hold for the scan to mean anything. */
const CODE = [/(^|\/)lib\/[^/]+\/libapp\.so$/, /(^|\/)App\.framework\/App$/, /(^|\/)classes\d*\.dex$/, /(^|\/)base\/dex\/classes\d*\.dex$/];
const isZip = (b) => b.length >= 4 && b.readUInt32LE(0) === 0x04034b50;
// Packages inside packages (an APK, its bundled plugin packages, what they hold). Deeper is refused,
// never scanned as compressed bytes.
const MAX_DEPTH = 8;

/**
 * Scans one artefact. Returns { findings: [{ artefact, file, marker }], code: [paths], files }.
 * Throws on a missing artefact, a package that cannot be read, is damaged or lists a name twice.
 *
 * A package (APK, AAB, IPA, bundled plugin package) is read IN MEMORY with the strict zip reader of
 * tools/audit/zip.mjs and never unpacked to disk: a Mac's file system keeps one of two names that
 * differ only in case (`res/2d.png`, `res/2D.png`), so the other file would never be scanned
 * (add-open-distribution task 1.21). A folder (a `.app`, a directory of outputs) is the exception:
 * it can only be read as the file system kept it, so what a case-insensitive file system lost
 * before the folder reached us cannot be seen here. Scan the package itself when there is one.
 */
export function scanArtefact(artefact, { markers = MARKERS } = {}) {
  const prepared = markers.map((m) => ({ ...m, needles: needles(m), applies: SCOPES[m.scope] ?? SCOPES.any }));
  const result = { artefact, findings: [], code: [], files: 0 };
  const report = (file, m) => {
    if (!result.findings.some((f) => f.file === file && f.marker.id === m.id)) result.findings.push({ artefact, file, marker: m });
  };
  const neverShipped = [...neverReleased(repoRoot), MOCK_STORE];
  const checkPath = (label, inner) => {
    const plugin = neverShippedFile(inner, neverShipped);
    if (plugin) report(label, { id: 'never-shipped-plugin', text: `${plugin}.golpo`, what: 'plugin that no finished version has' });
    const pathBuf = Buffer.from(inner, 'utf8');
    for (const m of prepared) if (m.needles.some((x) => pathBuf.includes(x))) report(label, m);
  };
  const scanFile = (buf, label, inner, depth) => {
    result.files += 1;
    if (CODE.some((re) => re.test(inner))) result.code.push(label);
    if (/(^|\/)kernel_blob\.bin$/.test(inner)) {
      report(label, { id: 'debug-kernel', text: 'kernel_blob.bin', what: 'debug Flutter kernel: not a release build' });
    }
    checkPath(label, inner);
    if (isZip(buf)) {
      if (depth >= MAX_DEPTH) throw new Error(`${label} is packed more than ${MAX_DEPTH} times; not scanned`);
      let entries;
      try {
        entries = readZipBytes(buf, { strict: true });
      } catch (e) {
        throw new Error(`cannot open ${label} as a zip: ${e.message}`);
      }
      if (entries.size === 0) throw new Error(`${label} is an empty zip`);
      for (const [name, read] of entries) {
        if (name.endsWith('/')) {
          checkPath(`${label}!${name}`, name); // an entry that is a folder: its name still counts
          continue;
        }
        let bytes;
        try {
          bytes = read();
        } catch (e) {
          throw new Error(`${label}!${name} cannot be read: ${e.message}`);
        }
        scanFile(bytes, `${label}!${name}`, name, depth + 1);
      }
      return;
    }
    for (const m of prepared) {
      if (!m.applies(inner)) continue;
      if (m.needles.some((x) => buf.includes(x))) report(label, m);
    }
  };
  const walk = (dir, base) => {
    for (const name of readdirSync(dir).sort()) {
      const path = join(dir, name);
      const st = lstatSync(path);
      if (st.isSymbolicLink()) continue;
      const inner = relative(base, path).split('\\').join('/');
      if (st.isDirectory()) walk(path, base);
      else if (st.isFile()) scanFile(readFileSync(path), inner, inner, 0);
    }
  };
  if (!existsSync(artefact)) throw new Error(`no such artefact: ${artefact}`);
  const st = lstatSync(artefact);
  if (st.isDirectory()) walk(artefact, artefact);
  else scanFile(readFileSync(artefact), basename(artefact), basename(artefact), 0);
  return result;
}

function show(m) {
  return m.text ?? `${m.bytes.length} bytes`;
}

/** The CLI. Returns the exit code; writes to the given streams. */
export function main(argv, { out = process.stdout, err = process.stderr } = {}) {
  let ca = existsSync(defaultCaPath) ? defaultCaPath : null;
  const artefacts = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--ca') {
      ca = argv[++i];
      if (!ca) {
        err.write('no-dev-trust: --ca needs a file\n');
        return 2;
      }
    } else if (a === '--no-ca') ca = null;
    else if (a.startsWith('-')) {
      err.write(`no-dev-trust: unknown option ${a}\n`);
      return 2;
    } else artefacts.push(a);
  }
  if (artefacts.length === 0) {
    err.write('usage: no-dev-trust.mjs [--ca FILE | --no-ca] ARTEFACT...\n');
    return 2;
  }
  let markers = [...MARKERS];
  if (ca) {
    try {
      markers = markers.concat(caMarkers(readFileSync(ca, 'utf8')));
    } catch (e) {
      err.write(`no-dev-trust: cannot read the development CA ${ca}: ${e.message}\n`);
      return 2;
    }
  }
  let code = 0;
  for (const artefact of artefacts) {
    let r;
    try {
      r = scanArtefact(artefact, { markers });
    } catch (e) {
      err.write(`no-dev-trust: FAIL ${artefact}: ${e.message}\n`);
      code = Math.max(code, 2);
      continue;
    }
    if (r.code.length === 0) {
      err.write(`no-dev-trust: FAIL ${artefact}: no compiled app code (libapp.so, App.framework/App or classes.dex) found; not an app artefact\n`);
      code = Math.max(code, 2);
      continue;
    }
    if (r.findings.length > 0) {
      for (const f of r.findings) {
        err.write(`no-dev-trust: FAIL ${artefact}: ${f.file}: ${f.marker.what} [${f.marker.id}] "${show(f.marker)}"\n`);
      }
      code = Math.max(code, 1);
      continue;
    }
    out.write(`no-dev-trust: ok ${artefact} (${r.files} files; code: ${r.code.join(', ')}; development CA ${ca ? 'checked' : 'not at hand, subject only'})\n`);
  }
  return code;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = main(process.argv.slice(2));
}
