// The structure of the releases repository that updaters depend on (add-open-distribution task 2.13, spec "Compatible with
// third-party updaters"): which assets a release holds, one release per tag, the pre-release flag, what "latest" is. The app
// announces an update without looking whether its APK is there, so a release that breaks these rules ends in a 404.
//
// Pure functions on what GitHub's API answers; no network, no file, no secret. Three users: `make release-publish` (task 4.9),
// which asks them about the uploaded draft before it is published and again about the published release, `make release-withdraw`
// (task 4.11), which asks which release has to be the latest afterwards, and the test
// `updater-compat` with its fake API, which also hands the answers to the app's own update-check test.
import { RELEASES_REPOSITORY } from './altstore.mjs';
import { ABIS, OPTIONAL_LISTED, SUMS_NAME, UNLISTED, apkNames, ipaName } from './assets.mjs';
import { computeVersion } from './version.mjs';

export const REPO = RELEASES_REPOSITORY;

/** Where anybody downloads an asset of a published release, without signing in. */
export const downloadUrl = (tag, name) => `https://github.com/${REPO}/releases/download/${tag}/${name}`;

/** The asset names one release of `version` must hold (the four APKs and the checksum list) and may hold. */
export const requiredAssets = (version) => [...apkNames(version), SUMS_NAME];
export const allowedAssets = (version) => [...requiredAssets(version), ipaName(version), ...UNLISTED.filter((n) => n !== SUMS_NAME), ...OPTIONAL_LISTED];

/** GitHub's rule for "latest release": the newest by creation date among the published, non-pre-release ones. */
export function latestOf(releases) {
  const live = releases.filter((r) => !r.draft && !r.prerelease);
  return live.sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at))[0] ?? null;
}

/** The release that has to be the latest: the highest stable version that is published, or null. A tag that is no version counts for nothing. */
export function newestStable(releases) {
  const stable = releases.filter((r) => !r.draft && !r.prerelease).flatMap((r) => {
    try {
      const version = computeVersion(r.tag_name);
      return version.prerelease ? [] : [{ r, code: version.code }];
    } catch {
      return [];
    }
  });
  return stable.sort((a, b) => b.code - a.code)[0]?.r ?? null;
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
    const names = r.assets.map((a) => a.name);
    for (const n of requiredAssets(version.name)) if (!names.includes(n)) problems.push(`${tag}: asset ${n} is missing`);
    const allowed = allowedAssets(version.name);
    for (const n of names) if (!allowed.includes(n)) problems.push(`${tag}: unexpected asset ${n} (renamed, or not part of the release)`);
    for (const n of new Set(names)) if (names.filter((m) => m === n).length > 1) problems.push(`${tag}: asset ${n} appears twice`);
    for (const a of r.assets) {
      if (a.state !== 'uploaded') problems.push(`${tag}: ${a.name} is not completely uploaded`);
      if (a.browser_download_url !== downloadUrl(tag, a.name)) problems.push(`${tag}: ${a.name} is not downloadable at the canonical address`);
    }
  }
  const expected = newestStable(all)?.tag_name ?? null;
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

/**
 * An uploaded draft as it will be seen once it is published, to ask structureProblems about it before that. GitHub gives the
 * assets of a draft another address (`untagged-...`), so the canonical one is filled in here and says nothing: the address is
 * checked on the published release.
 */
export const asPublished = (draft) => ({ ...draft, draft: false, assets: draft.assets.map((a) => ({ ...a, browser_download_url: downloadUrl(draft.tag_name, a.name) })) });
