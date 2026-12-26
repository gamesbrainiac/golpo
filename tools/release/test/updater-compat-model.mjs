// What updater-compat.test.mjs runs on (add-open-distribution task 2.13): the releases Golpo will publish, as GitHub
// answers about them, a FAKE releases API on localhost, and the structure rules third-party updaters (and the app's own
// update check) depend on. Names, versions and the SHA256SUMS name come from assets.mjs and version.mjs; nothing here
// defines them again. No network beyond 127.0.0.1, no token, no key.
import { createServer } from 'node:http';
import { RELEASES_REPOSITORY } from '../altstore.mjs';
import { ABIS, OPTIONAL_LISTED, SUMS_NAME, UNLISTED, apkNames, ipaName } from '../assets.mjs';
import { computeVersion } from '../version.mjs';

export const REPO = RELEASES_REPOSITORY;
const API = `/repos/${REPO}/releases`;
const apiUrl = (path) => `https://api.github.com${path}`;

/** The asset names one release of `version` must hold (the four APKs and the checksum list) and may hold. */
export const requiredAssets = (version) => [...apkNames(version), SUMS_NAME];
export const allowedAssets = (version) => [...requiredAssets(version), ipaName(version), ...UNLISTED.filter((n) => n !== SUMS_NAME), ...OPTIONAL_LISTED];
/** Every name a release publishes for `version` on a normal run: the required ones, the IPA and the detached files. */
export const publishedAssets = (version) => allowedAssets(version);

/**
 * One release as GitHub's API shows it. `prerelease` follows the tag unless overridden (the owner's mistake is an
 * override); `createdAt` orders releases for "latest" the way GitHub does. Overrides replace any field.
 */
export function plannedRelease(version, { id, createdAt, assetNames = publishedAssets(version), ...overrides }) {
  const tag = `v${version}`;
  const { prerelease } = computeVersion(tag);
  const release = {
    url: apiUrl(`${API}/${id}`),
    html_url: `https://github.com/${REPO}/releases/tag/${tag}`,
    id,
    tag_name: tag,
    target_commitish: 'main',
    name: `Golpo ${version}`,
    draft: false,
    prerelease,
    created_at: createdAt,
    published_at: createdAt,
    body: `Notes for Golpo ${version}.`,
    assets: assetNames.map((name, i) => ({
      url: apiUrl(`${API}/assets/${id * 10 + i}`),
      id: id * 10 + i,
      name,
      state: 'uploaded',
      browser_download_url: `https://github.com/${REPO}/releases/download/${tag}/${name}`,
    })),
  };
  return { ...release, ...overrides };
}

/** GitHub's rule for "latest release": the newest by creation date among the published, non-pre-release ones. */
export function latestOf(releases) {
  const live = releases.filter((r) => !r.draft && !r.prerelease);
  return live.sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at))[0] ?? null;
}

const NOT_FOUND = { message: 'Not Found', documentation_url: 'https://docs.github.com/rest/releases/releases#get-the-latest-release', status: '404' };

/**
 * The fake releases API on 127.0.0.1 (random port). `GET <API>` lists published releases, newest first;
 * `<API>/latest` is GitHub's latest; `<API>/tags/<tag>`; and `<API>?as=owner` stands in for the owner's authenticated
 * list, which also shows drafts. Returns { base, setReleases, requests, close }.
 */
export async function startFakeReleasesApi(initial = []) {
  let releases = initial;
  const requests = [];
  const server = createServer((req, res) => {
    requests.push(`${req.method} ${req.url}`);
    const url = new URL(req.url, 'http://127.0.0.1');
    const send = (status, body) => {
      res.writeHead(status, { 'content-type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify(body));
    };
    if (req.method !== 'GET') return send(405, { message: 'Method Not Allowed' });
    const newestFirst = (list) => [...list].sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at));
    if (url.pathname === API) {
      return send(200, newestFirst(url.searchParams.get('as') === 'owner' ? releases : releases.filter((r) => !r.draft)));
    }
    if (url.pathname === `${API}/latest`) {
      const latest = latestOf(releases);
      return latest ? send(200, latest) : send(404, NOT_FOUND);
    }
    if (url.pathname.startsWith(`${API}/tags/`)) {
      const tag = decodeURIComponent(url.pathname.slice(`${API}/tags/`.length));
      const found = newestFirst(releases.filter((r) => !r.draft)).find((r) => r.tag_name === tag);
      return found ? send(200, found) : send(404, NOT_FOUND);
    }
    return send(404, NOT_FOUND);
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  return {
    base: `http://127.0.0.1:${port}${API}`,
    setReleases: (next) => {
      releases = next;
    },
    requests,
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}

/** What an updater sees: JSON and status of one GET. */
export async function getJson(url) {
  const response = await fetch(url);
  return { status: response.status, body: await response.json() };
}

/** The pattern an updater is told to use for an ABI (a regular expression over asset names). */
export const updaterPattern = (abi) => new RegExp(`^golpo-open-.+-${abi.replace(/[-]/g, '\\-')}\\.apk$`);

/**
 * The problems of a releases repository, empty when updaters can work with it.
 * `all` is the owner's list (drafts included), `latest` the answer of `<API>/latest` (null for a 404).
 * `allowDrafts` accepts drafts (a withdrawn version is a draft on purpose).
 */
export function structureProblems({ all, latest, allowDrafts = false }) {
  const problems = [];
  const byTag = new Map();
  for (const r of all) byTag.set(r.tag_name, [...(byTag.get(r.tag_name) ?? []), r]);
  for (const [tag, list] of byTag) if (list.length > 1) problems.push(`${list.length} releases for tag ${tag} (one release per tag)`);
  const usable = [];
  for (const r of all) {
    const tag = r.tag_name;
    let version;
    try {
      version = computeVersion(tag);
    } catch (error) {
      problems.push(`${tag}: not a release tag (${error.message})`);
      continue;
    }
    if (r.draft) {
      if (!allowDrafts) problems.push(`${tag}: still a draft, updaters cannot see it`);
      continue;
    }
    if (r.prerelease !== version.prerelease) {
      problems.push(`${tag}: ${version.prerelease ? 'a release candidate must be marked as a pre-release' : 'a stable release must not be marked as a pre-release'}`);
    }
    usable.push({ r, version });
    const names = r.assets.map((a) => a.name);
    for (const n of requiredAssets(version.name)) if (!names.includes(n)) problems.push(`${tag}: asset ${n} is missing`);
    const allowed = allowedAssets(version.name);
    for (const n of names) if (!allowed.includes(n)) problems.push(`${tag}: unexpected asset ${n} (renamed, or not part of the release)`);
    for (const n of new Set(names)) if (names.filter((m) => m === n).length > 1) problems.push(`${tag}: asset ${n} appears twice`);
    for (const a of r.assets) {
      if (a.browser_download_url !== `https://github.com/${REPO}/releases/download/${tag}/${a.name}`) problems.push(`${tag}: ${a.name} is not downloadable at the canonical address`);
    }
  }
  const stable = usable.filter((u) => !u.version.prerelease && !u.r.prerelease).sort((a, b) => b.version.code - a.version.code);
  const expected = stable[0]?.r.tag_name ?? null;
  if ((latest?.tag_name ?? null) !== expected) {
    problems.push(`latest release is ${latest?.tag_name ?? 'none'}, expected ${expected ?? 'none'} (the newest stable version)`);
  }
  if (latest) {
    for (const abi of ABIS) {
      const picked = latest.assets.filter((a) => updaterPattern(abi).test(a.name));
      if (picked.length !== 1) problems.push(`latest ${latest.tag_name}: the pattern for ${abi} selects ${picked.length} assets, not exactly one`);
    }
  }
  return problems;
}

/** The cases of the test: a state of the repository, what the app should make of "latest" and whether the structure is fine. */
export function cases() {
  const day = (n) => `2026-12-${String(n).padStart(2, '0')}T10:00:00Z`;
  const r140 = () => plannedRelease('1.4.0', { id: 140, createdAt: day(10) });
  const r150 = (extra = {}) => plannedRelease('1.5.0', { id: 150, createdAt: day(20), ...extra });
  const rc160 = (extra = {}) => plannedRelease('1.6.0-rc.1', { id: 160, createdAt: day(22), ...extra });
  const without = (name) => publishedAssets('1.5.0').filter((n) => n !== name);
  const [universal, , , x86] = apkNames('1.5.0');
  return [
    { name: 'stable-releases', releases: [r140(), r150()], installed: '1.4.0', app: 'available:1.5.0', problems: [] },
    { name: 'prerelease-newer-than-stable', releases: [r140(), r150(), rc160()], installed: '1.4.0', app: 'available:1.5.0', problems: [] },
    { name: 'only-a-prerelease', releases: [rc160()], installed: '1.4.0', app: 'noRelease', problems: [] },
    { name: 'prerelease-marked-as-latest', releases: [r140(), r150(), rc160({ prerelease: false })], installed: '1.4.0', app: 'upToDate', problems: ['v1.6.0-rc.1: a release candidate must be marked as a pre-release', 'latest release is v1.6.0-rc.1, expected v1.5.0'] },
    { name: 'draft-left-behind', releases: [r140(), r150({ draft: true })], installed: '1.4.0', app: 'upToDate', problems: ['v1.5.0: still a draft'] },
    { name: 'two-releases-for-one-tag', releases: [r140(), r150(), plannedRelease('1.5.0', { id: 151, createdAt: day(21) })], installed: '1.4.0', app: 'available:1.5.0', problems: ['2 releases for tag v1.5.0'] },
    { name: 'renamed-asset', releases: [r140(), r150({ assets: plannedRelease('1.5.0', { id: 150, createdAt: day(20), assetNames: publishedAssets('1.5.0').map((n) => (n === universal ? 'golpo-open-1.5.0-universal-signed.apk' : n)) }).assets })], installed: '1.4.0', app: 'available:1.5.0', problems: [`asset ${universal} is missing`, 'unexpected asset golpo-open-1.5.0-universal-signed.apk'] },
    { name: 'missing-asset', releases: [r140(), plannedRelease('1.5.0', { id: 150, createdAt: day(20), assetNames: without(x86) })], installed: '1.4.0', app: 'available:1.5.0', problems: [`asset ${x86} is missing`, 'selects 0 assets'] },
    { name: 'older-stable-published-later', releases: [r150(), plannedRelease('1.4.1', { id: 141, createdAt: day(25) })], installed: '1.4.0', app: 'available:1.4.1', problems: ['latest release is v1.4.1, expected v1.5.0'] },
  ];
}
