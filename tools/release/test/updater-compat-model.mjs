// What updater-compat.test.mjs runs on (add-open-distribution task 2.13): the releases Golpo will publish, as GitHub
// answers about them, and a FAKE releases API on localhost. The structure rules that third-party updaters (and the app's own
// update check) depend on are in ../release-structure.mjs, which `make release-publish` uses on the real repository. Names,
// versions and the SHA256SUMS name come from assets.mjs and version.mjs; nothing here defines them again. No network beyond
// 127.0.0.1, no token, no key.
import { createServer } from 'node:http';
import { apkNames } from '../assets.mjs';
import { REPO, allowedAssets, latestOf, structureProblems, updaterPattern } from '../release-structure.mjs';
import { computeVersion } from '../version.mjs';

export { REPO, latestOf, structureProblems, updaterPattern };
const API = `/repos/${REPO}/releases`;
const apiUrl = (path) => `https://api.github.com${path}`;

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
