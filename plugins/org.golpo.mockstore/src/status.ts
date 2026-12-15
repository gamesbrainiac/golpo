// The status mapping every entry point of the mock store plugin shares (owner decision of 2026-12-15: a plugin never
// throws plugin-fault and sets only the reasons cancelled and not-found): 429 is rate-limited with retryAfterSeconds
// from Retry-After; 5xx, any other status that the caller does not handle itself and an answer that cannot be read
// are network with no reason, the detail in the message only.
type FetchResult = Awaited<ReturnType<typeof host.fetch>>;

/**
 * Throws for 429 and 5xx. `what` completes "The store ... " in the message (for example "the account request").
 * Returns for every other status: the caller handles those (and uses `unusable` for the rest).
 */
export function throwOnFault(answer: FetchResult, what: string): void {
  if (answer.status === 429) {
    const after = Number(answer.headers['retry-after']);
    throw new host.PluginError('rate-limited', 'The store is rate limiting ' + what, {
      retryAfterSeconds: Number.isFinite(after) && after >= 0 ? Math.ceil(after) : undefined,
    });
  }
  if (answer.status >= 500) throw new host.PluginError('network', 'The store failed to answer ' + what + ' (status ' + answer.status + ')');
}

/** A network error for an answer that is not what the entry point needs (wrong status or body). */
export function unusable(answer: FetchResult, what: string): Error {
  return new host.PluginError('network', 'The store sent an unusable answer to ' + what + ' (status ' + answer.status + ')');
}
