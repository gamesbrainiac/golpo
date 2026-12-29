// "No binaries in the code repository" (add-open-distribution task 4.16, spec "Signed APK on the public releases
// repository"): no release of the code repository carries an APK. Used by the `verify` step of release-prepare.
//
// It asks the GitHub API for the releases of the code repository (public read, no token: the owner's secrets are read by
// release-publish and release-withdraw only) and looks at the name and type of every asset. Three outcomes:
//   clean      every page was read and no asset is an APK;
//   found      at least one APK is attached (the names are listed);
//              Not counted: the test build that GitHub adds for a push to `main` (owner, 2026-12-29, bootstrap-foundation 7.32), a
//              pre-release `test-<8 characters>` with the one file `Golpo-Open-test-<the same>.apk`;
//   unchecked  the answer could not be read (no network, a refusal, a page that is not a list): never read as clean.
// The slug and the API address are checked against strict patterns first. Only 127.0.0.1 and localhost may replace
// api.github.com (a fake API in the tests).
import { spawnSync } from 'node:child_process';

export const GITHUB_API = 'https://api.github.com';
const SLUG = /^[A-Za-z0-9_.-]{1,100}\/[A-Za-z0-9_.-]{1,100}$/;
const REMOTE = /^(?:https:\/\/github\.com\/|git@github\.com:|ssh:\/\/git@github\.com\/)([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?\/?$/;
const APK_TYPE = 'application/vnd.android.package-archive';
const MAX_PAGES = 30;

/** Printable, short version of untrusted text. */
export function plain(text, max = 120) {
  const s = String(text).replace(/[^\x20-\x7e]/g, '?');
  return s.length > max ? `${s.slice(0, max)}...` : s;
}

/** `owner/name` of the code repository: the option, else `origin`; null when neither is a GitHub repository. */
export function codeRepoSlug(root, option) {
  if (option !== undefined && option !== '') return SLUG.test(option) ? option : null;
  const r = spawnSync('git', ['-C', root, 'remote', 'get-url', 'origin'], { encoding: 'utf8' });
  if (r.status !== 0) return null;
  const m = REMOTE.exec(r.stdout.trim());
  return m ? `${m[1]}/${m[2]}` : null;
}

/** The API address to use, or null when the override is not a local fake. */
export function apiBase(option) {
  if (option === undefined || option === '') return GITHUB_API;
  let u;
  try { u = new URL(option); } catch { return null; }
  if (u.protocol === 'https:' && option === GITHUB_API) return GITHUB_API;
  if (u.protocol === 'http:' && (u.hostname === '127.0.0.1' || u.hostname === 'localhost') && !u.username && !u.search && !u.hash) {
    return `http://${u.host}`;
  }
  return null;
}

const isApk = (asset) => typeof asset?.name === 'string' && (/\.apk$/i.test(asset.name) || asset.content_type === APK_TYPE);

/** The test build of a push (tools/ci/prerelease-job.yml), and nothing else: a pre-release, its tag, and its one asset's name. */
const isTestBuild = (release) => release?.prerelease === true && /^test-[0-9a-f]{8}$/.test(release.tag_name)
  && release.assets?.length === 1 && release.assets[0]?.name === `Golpo-Open-${release.tag_name}.apk`;

/**
 * { status: 'clean' | 'found' | 'unchecked', apks: ['<tag>: <asset>'], reason }.
 * `fetchImpl` is for tests; the default is the global fetch.
 */
export async function checkNoBinaries({ slug, api = GITHUB_API, fetchImpl = fetch, timeoutMs = 15000 }) {
  if (!SLUG.test(slug ?? '')) return { status: 'unchecked', apks: [], reason: 'the code repository is not a GitHub owner/name' };
  const apks = [];
  for (let page = 1; page <= MAX_PAGES; page += 1) {
    let list;
    try {
      const res = await fetchImpl(`${api}/repos/${slug}/releases?per_page=100&page=${page}`, {
        headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'golpo-release-tools' },
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (!res.ok) return { status: 'unchecked', apks: [], reason: `GitHub answered ${res.status} for the releases of ${slug}` };
      list = await res.json();
    } catch (e) {
      return { status: 'unchecked', apks: [], reason: `the releases of ${slug} could not be read (${plain(e?.cause?.code ?? e?.message ?? e, 60)})` };
    }
    if (!Array.isArray(list)) return { status: 'unchecked', apks: [], reason: `GitHub's answer for the releases of ${slug} is not a list` };
    for (const release of list) {
      if (isTestBuild(release)) continue;
      for (const asset of Array.isArray(release?.assets) ? release.assets : []) {
        if (isApk(asset)) apks.push(`${plain(release.tag_name ?? '(no tag)', 40)}: ${plain(asset.name, 80)}`);
      }
    }
    if (list.length < 100) return { status: apks.length ? 'found' : 'clean', apks, reason: '' };
  }
  return { status: 'unchecked', apks: [], reason: `${slug} has more than ${MAX_PAGES * 100} releases` };
}
