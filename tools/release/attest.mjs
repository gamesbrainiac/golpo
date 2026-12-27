// The attestation seam (add-open-distribution task 4.15). A release ships SHA-256 checksums and signatures only: no hosted
// build attestation is made (owner decision of 2026-12-23), and nothing probes whether a host could make one. This file
// only holds the place where one could be added later without changing the shape of the pipeline.
//
// `attest(assets)` is the hook. In this version it returns no records. To add a hosted attestation, implement it here:
// return one record per attestation made, and throw an error with an `asset` property (the name of the asset) when one
// cannot be made.
//
// `attestBeforePublish` is what the publish step (`release-publish`, planned: task 4.9) calls, and the only place where
// the order is enforced: the checksum and signing steps must be done (SHA256SUMS and the two signatures are among the
// assets), then the hook runs, and only after it returned is the draft release published. A hook that throws means that
// nothing is published, and the error names the asset. No dependency; the API is passed in, so tests use a stub.
import { PROVENANCE_NAME, SIGNED_FILES, signatureName } from './release-signature.mjs';

/** Records of the hosted attestations made for `assets`: none in this version. */
export async function attest(_assets) {
  return [];
}

export class AttestationError extends Error {
  constructor(message, { asset, assets } = {}) {
    super(message);
    this.name = 'AttestationError';
    this.asset = asset;
    this.assets = assets ?? [];
  }
}

const nameOf = (asset) => (typeof asset === 'string' ? asset : asset?.name);

/** The files that must exist before the hook runs: SHA256SUMS, provenance and the signatures of the two signed files. */
export const REQUIRED_BEFORE_ATTEST = Object.freeze([...SIGNED_FILES, ...SIGNED_FILES.map(signatureName)]);

/** Refuses (AttestationError) unless the checksum and signing steps are visibly done in `assets`. Returns the names. */
export function checkStepOrder(assets) {
  if (!Array.isArray(assets) || assets.length === 0) throw new AttestationError('no assets to attest');
  const names = assets.map(nameOf);
  const missing = REQUIRED_BEFORE_ATTEST.filter((n) => !names.includes(n));
  if (missing.length) {
    throw new AttestationError(
      `the attestation step runs after checksums and signing, and ${missing.join(', ')} ${missing.length === 1 ? 'is' : 'are'} not among the assets (${PROVENANCE_NAME} and SHA256SUMS must be signed first)`,
      { assets: names },
    );
  }
  return names;
}

/**
 * Runs the order check, the hook and then `api.publishDraft(assets)`, in that order, and nothing else.
 * - the hook returns no records: the same assets are published, unchanged;
 * - the hook returns records: they are passed on as `records` (the publish step decides what to do with them);
 * - the hook throws: `api.publishDraft` is never called and the AttestationError names the asset
 *   (`error.asset`, taken from the hook's own error; when it names none, every asset is named).
 * `hook` is replaceable in tests.
 */
export async function attestBeforePublish({ assets, api, hook = attest }) {
  const names = checkStepOrder(assets);
  let records;
  try {
    records = await hook(assets);
  } catch (error) {
    const asset = error?.asset ?? null;
    const subject = asset ? `asset ${asset}` : `assets ${names.join(', ')}`;
    throw new AttestationError(`attestation failed for ${subject}: ${error?.message ?? error}; nothing was published`, {
      asset: asset ?? undefined,
      assets: names,
    });
  }
  if (!Array.isArray(records)) throw new AttestationError(`the attestation hook must return an array of records, not ${typeof records}; nothing was published`, { assets: names });
  const published = await api.publishDraft(assets, records);
  return { records, published };
}
