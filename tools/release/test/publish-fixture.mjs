// `make release-publish` (task 4.9) in a throwaway repository, against a FAKE GitHub on 127.0.0.1. The repository holds the
// real tools, a tagged commit, a build result made of stand-in files, approved notes and the public halves of two THROWAWAY
// keys, which are made at run time in the temp folder and deleted with it. Nothing here can reach GitHub: the addresses are
// those of the fake, and `gh` is a script that prints a name.
import { chmodSync, copyFileSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createHash, createPrivateKey, randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { delimiter, dirname, join } from 'node:path';
import { REPO, downloadUrl, latestOf } from '../release-structure.mjs';
import { ipaName } from '../assets.mjs';
import { planCode, readBuildResult } from '../plan-step.mjs';
import { IDENTITY_NAME, PIN_FILES } from '../provenance.mjs';
import { PUBLIC_KEY_FILE, SIGNED_FILES, publicKeyLine, signFile, signatureName } from '../release-signature.mjs';
import { addresses, gitBlobSha } from '../releases-api.mjs';
import { runPublish } from '../release-publish.mjs';
import { computeVersion } from '../version.mjs';
import { REAL_ROOT, runCommand } from './android-open-fixture.mjs';
import { makeKey } from './provenance-fixture.mjs';
import { createSignFixture, git, runSign } from './sign-apk-fixture.mjs';

export const OWNER = REPO.split('/')[0];
export const NOTES = '## What is new\n\n- You can now jump between chapters.\n- Fixed a crash on start.\n';
/** Shaped like a token, made up anew in every run. */
export const makeToken = () => `github_pat_${randomBytes(24).toString('hex')}`;
const sha = (data) => createHash('sha256').update(data).digest('hex');
/** A PNG as far as the checks look (signature, header chunk with the size); `seed` makes the bytes differ. */
export function fakePng(width, height, seed) {
  const head = Buffer.alloc(33);
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).copy(head);
  head.writeUInt32BE(13, 8);
  head.write('IHDR', 12, 'latin1');
  head.writeUInt32BE(width, 16);
  head.writeUInt32BE(height, 20);
  return Buffer.concat([head, Buffer.from(`not a real picture: ${seed}`)]);
}
/** The pictures of the source as the owner's real ones: file name -> bytes. None of them is a placeholder. */
export const artFiles = (seed = 'real') => ({
  'icon.png': fakePng(512, 512, `${seed} icon`),
  ...Object.fromEntries([1, 2, 3].map((n) => [`screenshot-${n}.png`, fakePng(1290, 2796, `${seed} ${n}`)])),
});
const base = JSON.parse(readFileSync(join(REAL_ROOT, 'tools/release/altstore/base.json'), 'utf8'));

/** A release as it was published earlier, with all its assets. */
export function oldRelease(version, { id, draft = false, createdAt = '2026-12-01T10:00:00Z', names } = {}) {
  const tag = `v${version}`;
  const files = names ?? ['universal.apk', 'arm64-v8a.apk', 'armeabi-v7a.apk', 'x86_64.apk'].map((n) => `golpo-open-${version}-${n}`).concat(ipaName(version), 'SHA256SUMS', 'SHA256SUMS.sig', 'provenance.json', 'provenance.json.sig', 'golpo-release.pub');
  return { id, tag_name: tag, name: tag, body: 'old', draft, prerelease: computeVersion(tag).prerelease, created_at: createdAt, assets: files.map((name, i) => ({ id: id * 100 + i, name, size: 3, state: 'uploaded', data: Buffer.from('old') })) };
}

/**
 * The fake GitHub: { url, state, requests, fault, close }. `state` is { releases, files (of the branch, path -> text), head,
 * login, repo }. `fault(match, what, times)`: a request whose `METHOD path` matches gets what: a status number, 'drop' (the
 * connection is cut and nothing happens), 'lost' (it happens, but the answer is lost), { late: n } (the answer is 502, and it happens
 * just before the n-th request after it) or a function (state, request) -> void that changes the state before the normal answer.
 */
export async function startFakeGitHub({ token, releases = [], files = { 'README.md': 'releases\n' } } = {}) {
  const state = { releases: [...releases], files: { ...files }, commits: [], login: OWNER, repo: { full_name: REPO, private: false, archived: false, default_branch: 'main' }, blobs: new Map(), gitBlobs: new Map() };
  let next = 1000;
  const commitId = () => sha(`commit ${next++}`).slice(0, 40);
  state.head = commitId();
  state.commits.push({ sha: state.head, message: 'start', files: { ...files } });
  const trees = new Map();
  const made = new Map();
  const faults = [];
  const requests = [];
  const waiting = []; // the changes that come late
  const server = createServer((req, res) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('error', () => {});
    req.on('end', () => {
      for (const w of waiting) if (--w.left === 0) w.carryOut();
      answer(req, res, Buffer.concat(chunks));
    });
    const answer = (req, res, body, late = false) => {
      const url = new URL(req.url, 'http://x');
      const line = `${req.method} ${url.pathname}`;
      const signedIn = req.headers.authorization === `Bearer ${token}`;
      if (!late) requests.push({ line, url: req.url, authorization: req.headers.authorization ?? null });
      const fault = late ? undefined : faults.find((f) => f.times > 0 && f.match.test(line));
      let lost = false;
      if (fault) {
        fault.times -= 1;
        if (fault.what === 'drop') return req.socket.destroy();
        if (fault.what === 'lost') lost = true;
        else if (fault.what.late) {
          waiting.push({ left: fault.what.late, carryOut: () => answer(req, { writeHead() {}, end() {} }, body, true) });
          res.writeHead(502);
          return res.end('bad gateway');
        } else if (typeof fault.what === 'function') fault.what(state, { url });
        else {
          res.writeHead(fault.what, { 'content-type': 'application/json' });
          return res.end(JSON.stringify({ message: `made up fault for ${req.headers.authorization}` }));
        }
      }
      const send = (status, value, headers = {}) => {
        if (lost) return req.socket.destroy();
        res.writeHead(status, { 'content-type': 'application/json', ...headers });
        return res.end(value === null || Buffer.isBuffer(value) ? value : JSON.stringify(value));
      };
      const none = () => send(404, { message: 'Not Found' });
      const json = () => JSON.parse(body.toString('utf8'));
      const at = `http://127.0.0.1:${server.address().port}`;
      const shown = (r) => ({ ...r, assets: r.assets.map(({ data, ...a }) => ({ ...a, browser_download_url: r.draft ? `https://github.com/${REPO}/releases/download/untagged-${r.id}/${a.name}` : downloadUrl(r.tag_name, a.name) })) });

      // what everybody may ask
      const web = new RegExp(`^/web/${REPO}/releases/download/([^/]+)/([^/]+)$`).exec(url.pathname);
      if (web) {
        const asset = state.releases.find((r) => !r.draft && r.tag_name === web[1])?.assets.find((a) => a.name === web[2]);
        return asset ? send(200, req.method === 'HEAD' ? null : asset.data) : none();
      }
      const blob = /^\/blob\/(\d+)$/.exec(url.pathname);
      if (blob) return req.headers.authorization ? send(400, { message: 'a token was sent to the host of the files' }) : send(200, state.blobs.get(Number(blob[1])) ?? Buffer.alloc(0));

      if (!signedIn) return send(401, { message: 'Bad credentials' });
      if (line === 'GET /user') return send(200, { login: state.login });
      const [, uploads, rest] = new RegExp(`^(/uploads)?/repos/${REPO}(/.*|)$`).exec(url.pathname) ?? [];
      if (rest === undefined) return send(403, { message: 'Resource not accessible by personal access token' });
      const m = (method, re) => (req.method === method ? new RegExp(`^${re}$`).exec(rest) : null);
      const release = (id) => state.releases.find((r) => r.id === Number(id));
      let found;
      if (uploads) {
        found = m('POST', '/releases/(\\d+)/assets');
        const r = found && release(found[1]);
        if (!r) return none();
        const asset = { id: next++, name: url.searchParams.get('name'), size: body.length, state: 'uploaded', data: body };
        r.assets.push(asset);
        return send(201, { ...asset, data: undefined });
      }
      if (m('GET', '')) return send(200, state.repo);
      if (m('GET', '/releases')) return send(200, Number(url.searchParams.get('page')) > 1 ? [] : state.releases.map(shown));
      if (m('GET', '/releases/latest')) {
        const latest = state.releases.find((r) => r.tag_name === state.latestIs) ?? state.releases.find((r) => !r.draft && r.latest) ?? latestOf(state.releases);
        return latest ? send(200, shown(latest)) : none();
      }
      if (m('POST', '/releases')) {
        const r = { id: next++, created_at: '2027-01-15T11:00:00Z', assets: [], ...json() };
        state.releases.push(r);
        return send(201, shown(r));
      }
      if ((found = m('GET', '/releases/assets/(\\d+)'))) {
        const asset = state.releases.flatMap((r) => r.assets).find((a) => a.id === Number(found[1]));
        if (!asset) return none();
        state.blobs.set(asset.id, asset.served ?? asset.data);
        return send(302, null, { location: state.sendTo ?? `${at}/blob/${asset.id}` });
      }
      if ((found = m('(?:GET|PATCH|DELETE)'.includes(req.method) ? req.method : '', '/releases/(\\d+)'))) {
        const r = release(found[1]);
        if (!r) return none();
        if (req.method === 'DELETE') {
          state.releases = state.releases.filter((x) => x !== r);
          return send(204, null);
        }
        if (req.method === 'PATCH') {
          if (r.immutable) return send(422, { message: 'Release is immutable' });
          const { make_latest: latest, ...fields } = json();
          Object.assign(r, fields);
          if (state.immutableReleases && !r.draft) r.immutable = true;
          if (latest === 'true') state.releases.forEach((x) => (x.latest = x === r));
        }
        return send(200, shown(r));
      }
      if (m('GET', '/git/ref/heads/main')) return send(200, { object: { sha: state.head } });
      if ((found = m('GET', '/contents/(.+)'))) {
        const text = state.files[found[1]];
        if (text !== undefined) return send(200, { type: 'file', encoding: 'base64', content: Buffer.from(text).toString('base64') });
        const inside = Object.keys(state.files).filter((f) => f.startsWith(`${found[1]}/`)).map((f) => f.slice(found[1].length + 1));
        return inside.length ? send(200, [...new Set(inside.map((f) => f.split('/')[0]))].map((name) => ({ name, type: inside.includes(name) ? 'file' : 'dir', sha: inside.includes(name) ? gitBlobSha(Buffer.from(state.files[`${found[1]}/${name}`])) : 'f'.repeat(40) }))) : none();
      }
      if ((found = m('GET', '/compare/([0-9a-f]{40})\\.\\.\\.([0-9a-f]{40})'))) {
        const line_ = (id) => (id ? [id, ...line_(made.get(id)?.parents[0])] : []);
        const [from, to] = [line_(found[1]), line_(found[2])];
        return send(200, { status: from[0] === to[0] ? 'identical' : to.includes(from[0]) ? 'ahead' : from.includes(to[0]) ? 'behind' : 'diverged' });
      }
      if (m('GET', '/git/commits/[0-9a-f]{40}')) return send(200, { tree: { sha: 'base' } });
      if (m('POST', '/git/blobs')) {
        const { content, encoding } = json();
        const bytes = Buffer.from(content, encoding === 'base64' ? 'base64' : 'utf8');
        state.gitBlobs.set(gitBlobSha(bytes), bytes);
        return send(201, { sha: gitBlobSha(bytes) });
      }
      if (m('POST', '/git/trees')) {
        const id = commitId();
        trees.set(id, json().tree.map((e) => (e.sha ? { ...e, content: state.gitBlobs.get(e.sha) } : e)));
        return send(201, { sha: id });
      }
      if (m('POST', '/git/commits')) {
        const id = commitId();
        made.set(id, json());
        return send(201, { sha: id });
      }
      if (m('PATCH', '/git/refs/heads/main')) {
        const { sha: id, force } = json();
        const c = made.get(id);
        if (id === state.head) return send(200, { object: { sha: id } });
        if (force !== false || c.parents[0] !== state.head) return send(422, { message: 'Update is not a fast forward' });
        const changed = Object.fromEntries(trees.get(c.tree).map((e) => [e.path, e.content]));
        Object.assign(state.files, changed);
        state.head = id;
        state.commits.push({ sha: id, message: c.message, files: changed });
        return send(200, { object: { sha: id } });
      }
      return none();
    };
  });
  /** The newest commit object reaches the branch, although no update of the branch was answered. */
  state.commitMade = () => {
    const [id, c] = [...made].at(-1);
    const files = Object.fromEntries(trees.get(c.tree).map((e) => [e.path, e.content]));
    Object.assign(state.files, files);
    state.head = id;
    state.commits.push({ sha: id, message: c.message, files });
  };
  /** Somebody else commits on the branch. */
  state.commitByOther = () => {
    const id = commitId();
    made.set(id, { parents: [state.head] });
    state.head = id;
    return id;
  };
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return {
    url: `http://127.0.0.1:${server.address().port}`,
    state,
    requests,
    fault: (match, what, times = 1) => faults.push({ match, what, times }),
    close: () => new Promise((done) => { server.closeAllConnections(); server.close(done); }),
  };
}

const put = (file, text) => {
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, text);
};

/** The status line the owner's approval writes; made here because no test approves through the tool. */
export const approved = (body) => `<!-- golpo-release-notes status=approved sha256=${sha(body)} -->\n${body}`;

/** The repository with the finished `make release-prepare` of `tag`. */
export function createPublishFixture({ tag = 'v1.4.0' } = {}) {
  const f = createSignFixture();
  const version = computeVersion(tag);
  Object.assign(f, { tag, version, token: makeToken(), signingKey: makeKey(f, { name: 'signing.key' }) });
  for (const n of readdirSync(join(REAL_ROOT, 'tools/release')).filter((n) => /\.(?:mjs|sh)$/.test(n)).concat('altstore', 'schema')) cpSync(join(REAL_ROOT, 'tools/release', n), join(f.root, 'tools/release', n), { recursive: true });
  for (const n of [...PIN_FILES, 'tools/docs-check', 'tools/ci', 'tools/hooks']) {
    if (n === 'app/android/settings.gradle.kts' || existsSync(join(REAL_ROOT, n))) cpSync(join(REAL_ROOT, n), join(f.root, n), { recursive: true });
  }
  // the pictures of the source: real ones (not the placeholders of the repository), in their own folder that the run is told about
  f.artDir = join(f.root, 'tools/release/altstore');
  for (const [name, bytes] of Object.entries(artFiles())) writeFileSync(join(f.artDir, name), bytes);
  put(join(f.root, PUBLIC_KEY_FILE), publicKeyLine(f.signingKey.raw));
  put(join(f.root, 'app/pubspec.yaml'), `name: golpo\nversion: ${version.name}+${version.code}\n`);
  put(join(f.root, 'CHANGELOG.md'), `# Changelog\n\n## ${version.name}\n\nThings.\n`);
  copyFileSync(join(REAL_ROOT, 'Makefile'), join(f.root, 'Makefile'));
  git(f, 'add', '-A');
  git(f, 'commit', '-q', '-m', 'release');
  git(f, 'branch', '-M', 'main');
  git(f, 'tag', tag);

  // the repository holds the real .fvmrc, so the build asks for `fvm flutter`: that is the stand-in too
  writeFileSync(join(f.bin, 'fvm'), `#!/bin/sh\n[ "$1" = flutter ] || exit 9\nshift\nexec ${JSON.stringify(join(f.bin, 'flutter'))} "$@"\n`, { mode: 0o755 });
  const built = runCommand(f, [tag]);
  if (built.code !== 0) throw new Error(built.out);
  f.result = join(f.root, 'build/release', version.name);
  mkdirSync(f.result, { recursive: true });
  renameSync(join(f.root, 'build/release/android-open'), join(f.result, 'android-open'));
  put(join(f.result, 'android-store', `golpo-store-${version.name}.aab`), 'a stand-in bundle');
  put(join(f.result, 'ios-store', `golpo-store-${version.name}.xcarchive`, 'Info.plist'), 'a stand-in archive');
  put(join(f.result, 'ios-open', ipaName(version.name)), 'a stand-in IPA');
  put(join(f.result, 'ios-open', 'BUILD-RECORD.json'), '{}');
  const pins = Object.fromEntries([...readFileSync(join(f.root, 'tools/versions.env'), 'utf8').matchAll(/^(\w+)=(.*)$/gm)].map((m) => [m[1], m[2]]));
  put(join(f.result, IDENTITY_NAME), JSON.stringify({
    format: 1, tag, commit: git(f, 'rev-parse', 'HEAD'), run: '20270115T093000Z-1a2b3c4d',
    toolchain: { flutter: pins.FLUTTER_VERSION, dart: pins.DART_VERSION, node: pins.NODE_VERSION, jdk: `${pins.JDK_VERSION}.0.12`, androidBuildTools: pins.ANDROID_BUILD_TOOLS, xcode: '26.2' },
    pinFiles: Object.fromEntries(PIN_FILES.map((n) => [n, sha(readFileSync(join(f.root, n)))])),
  }));
  f.notes = join(f.root, 'build/release/notes-draft.md');
  writeFileSync(f.notes, approved(NOTES));
  f.code = () => planCode({ tag, notesHash: sha(NOTES), built: readBuildResult(f.result, version.name) });

  // a `gh` that knows one name and nothing else
  f.gh = (name) => {
    writeFileSync(join(f.bin, 'gh'), `#!/bin/sh\necho "gh $*" >> ${JSON.stringify(join(f.base, 'gh.log'))}\n[ "$*" = "config get -h github.com user" ] || exit 9\n${name === null ? 'exit 1' : `echo '${name}'`}\n`);
    chmodSync(join(f.bin, 'gh'), 0o755);
  };
  f.gh(OWNER);
  // checkAndroidOpen and findBuildTool look in this process's environment
  f.inEnv = async (body) => {
    const names = ['PATH', 'ANDROID_HOME', 'ANDROID_SDK_ROOT', 'GOLPO_MANIFEST_DUMP'];
    const before = Object.fromEntries(names.map((n) => [n, process.env[n]]));
    for (const n of names) process.env[n] = f.env[n];
    try {
      return await body();
    } finally {
      for (const n of names) {
        if (before[n] === undefined) delete process.env[n];
        else process.env[n] = before[n];
      }
    }
  };

  // the APKs are signed once, by the real sign-apk.sh, and that result serves every run of the tests that is not about signing
  let signedApks = null;
  const apks = async ({ input, out }) => {
    if (!signedApks) {
      signedApks = join(f.base, 'signed-apks');
      const r = runSign(f, { args: [join(f.root, 'tools/release/sign-apk.sh'), tag, '--keystore', f.key.file, '--in', input, '--out', signedApks, '--password-stdin'] });
      if (r.code !== 0) throw new Error(r.out);
    }
    cpSync(signedApks, out, { recursive: true });
    return 0;
  };
  const release = async ({ dir }) => {
    const privateKey = createPrivateKey({ key: readFileSync(f.signingKey.file), passphrase: f.signingKey.passphrase });
    for (const file of SIGNED_FILES) writeFileSync(join(dir, signatureName(file)), signFile({ data: readFileSync(join(dir, file)), tag, file, privateKey }));
    return 0;
  };
  f.sign = { apks, release };

  /** One run in this process: { error, out, asked }. `asked` lists what the run asked for, in order. */
  f.run = async (github, { answers = {}, isTerminal = true, ...options } = {}) => {
    let out = '';
    const asked = [];
    const log = (what, value) => (asked.push(what), value);
    const io = {
      isTerminal,
      write: (t) => (out += t),
      ask: async (q) => (/^Plan code/.test(q) ? log('plan', answers.plan ?? f.code()) : /type off when/.test(q) ? log('immutable', answers.immutable ?? '') : log('tag', answers.tag ?? tag)),
      askToken: async () => log('token', answers.token ?? f.token),
    };
    const sign = { apks: (o) => log('apks', f.sign.apks(o)), release: (o) => log('release', f.sign.release(o)) };
    const error = await f.inEnv(() => runPublish({
      root: f.root, tag, keystore: f.key.file, signingKey: f.signingKey.file, defaultBranch: 'main', io, sign, account: async () => OWNER,
      artDir: f.artDir, placeholders: join(f.artDir, 'placeholders.sha256'), at: addresses(github.url), now: () => new Date('2027-01-15T10:00:00Z'), wait: async () => {}, ...options,
    }).then(() => null, (e) => e));
    return { error, out, asked };
  };
  /** Takes the signed files of a good run away, so that the next one can start. */
  f.reset = () => rmSync(join(f.result, 'public'), { recursive: true, force: true });
  f.leftovers = () => readdirSync(f.result).filter((n) => ['public', 'publishing'].includes(n));
  f.path = `${f.bin}${delimiter}${process.env.PATH}`;
  return f;
}

/** The releases repository after its first stable release: the release, its ledger entry and a source that lists it. */
export function withRelease(version = '1.3.2') {
  const source = structuredClone(base);
  source.apps[0].versions = [{ version, buildVersion: String(computeVersion(`v${version}`).code), date: '2026-12-01T10:00:00Z', size: 3, downloadURL: downloadUrl(`v${version}`, ipaName(version)), minOSVersion: '16.1', localizedDescription: 'old' }];
  return {
    releases: [oldRelease(version, { id: 13 })],
    files: { 'README.md': 'releases\n', [`checksums/${version}/SHA256SUMS`]: 'old\n', 'altstore/source.json': `${JSON.stringify(source, null, 2)}\n`, ...Object.fromEntries(Object.entries(artFiles()).map(([n, b]) => [`altstore/art/${n}`, b])) },
  };
}
