import type { MockState } from './state/store.ts';

/** The faults the admin interface can switch on. The names are the wire names of `POST /admin/faults`. */
export const FAULT_KINDS = ['expired-token', 'rate-limit', 'slow-response', 'corrupt-file', 'insufficient-credit'] as const;
export type FaultKind = (typeof FAULT_KINDS)[number];

/** Bounds of the parameters (a typo must not hang a test or park a client for an hour). */
export const MAX_RETRY_AFTER_SECONDS = 3600;
export const DEFAULT_RETRY_AFTER_SECONDS = 1;
/** Longer than the app waits for an answer (`fetchResponseHeadTimeoutMs`, ten seconds), so its timeout can be tested. */
export const MAX_DELAY_MS = 20_000;
export const DEFAULT_DELAY_MS = 100;
export const MAX_FAULT_TIMES = 10_000;
export const MAX_CHAPTER_INDEX = 9_999;

/**
 * One switched-on fault. There is at most one per kind and scope (setting it again replaces it). `accountId` is
 * the account it is scoped to, or null for a global fault. `remaining` is how many triggerings are left
 * (null: until cleared); the fault removes itself when the last one is used.
 */
export interface Fault {
  kind: FaultKind;
  accountId: string | null;
  remaining: number | null;
  /** `rate-limit`: the `Retry-After` value. */
  retryAfterSeconds?: number;
  /** `slow-response`: the delay before the handler runs. */
  delayMs?: number;
  /** `corrupt-file`: only this chapter (0-based); absent means every chapter. */
  chapter?: number;
}

/**
 * The fault of `kind` that applies to `accountId` (null: no account is known): the account's own fault wins over
 * the global one of the same kind (its parameters are used, the global one is not consumed). `match` narrows
 * which faults qualify (corrupt-file's chapter filter), so a non-matching per-account fault does not shadow a
 * matching global one.
 */
export function activeFault(
  state: MockState,
  kind: FaultKind,
  accountId: string | null,
  match: (f: Fault) => boolean = () => true,
): Fault | undefined {
  const own = accountId === null ? undefined : state.faults.find((f) => f.kind === kind && f.accountId === accountId && match(f));
  return own ?? state.faults.find((f) => f.kind === kind && f.accountId === null && match(f));
}

/** Counts one triggering of `fault`; a fault with a `times` budget is removed after its last. */
export function trigger(state: MockState, fault: Fault): void {
  if (fault.remaining === null) return;
  fault.remaining -= 1;
  if (fault.remaining <= 0) state.faults = state.faults.filter((f) => f !== fault);
}

/**
 * The bytes the `corrupt-file` fault serves: the true ciphertext with the first and the last byte of the file
 * (offsets 0 and size - 1) XORed with 0xFF. Length is unchanged; a range response is exactly the slice of the
 * corrupt whole file, so ranges stay self-consistent. `start` is the absolute offset of the first chunk.
 */
export function* corruptChunks(chunks: Iterable<Buffer>, start: number, size: number): Generator<Buffer> {
  let offset = start;
  for (const chunk of chunks) {
    const out = Buffer.from(chunk);
    for (const position of new Set([0, size - 1])) {
      const index = position - offset;
      if (index >= 0 && index < out.length) out[index] = (out[index] as number) ^ 0xff;
    }
    offset += out.length;
    yield out;
  }
}
