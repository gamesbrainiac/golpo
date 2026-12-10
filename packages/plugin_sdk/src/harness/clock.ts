// The mock host's controllable clock (task REF-113, add-reference-plugins
// spec plugin-sdk "Mock host enforces permissions like the app": "a
// controllable clock").
//
// A MockClock stands still until the test moves it (`advance`, `set`). When a
// mock host is given one, nothing in the mock reads real time:
//
//   - the plugin's own `Date.now()` and `new Date()` inside the harness engine
//     (the engine's CLOCK_REALTIME is answered from the clock; it is sent to
//     the worker with every call and every host answer, so it is frozen while
//     plugin code runs and moves only when the test moves it). This is what
//     drives a plugin's cache expiry, request spacing and descriptor
//     `expiresAt` in tests;
//   - the time stamp of every captured host.log entry;
//   - a secure store locked until a given time (`FakeSecureStorage.lockUntil`).
//
// What it does NOT control (they run on real time, as in the app, because they
// are the sandbox's own protection and must stop a runaway plugin whatever the
// test does): the engine's CPU budget (pluginCpuBudgetMs, a thread CPU clock),
// the wall-clock deadlines of a load and of a call (pluginLoadDeadlineMs,
// pluginCallDeadlineMs) and the monotonic clock (`performance.now()` is not a
// sandbox global). Record mode's real requests also use real time for their
// 20 s deadline (fetchDeadlineMs).

/** Something that tells the time, in milliseconds since the Unix epoch. */
export interface Clock {
  now(): number;
}

/** Real time. */
export const systemClock: Clock = { now: () => Date.now() };

/** The default start of a MockClock: 2026-01-01T00:00:00Z, so tests never depend on the day they run. */
export const MOCK_CLOCK_START_MS = Date.UTC(2026, 0, 1);

/** A clock that moves only when told to. */
export class MockClock implements Clock {
  private ms: number;

  /** `start`: epoch milliseconds or an ISO 8601 date-time (default MOCK_CLOCK_START_MS). */
  constructor(start: number | string = MOCK_CLOCK_START_MS) {
    this.ms = MockClock.toMs(start);
  }

  private static toMs(time: number | string): number {
    const ms = typeof time === 'string' ? Date.parse(time) : time;
    if (!Number.isSafeInteger(ms) || ms < 0) throw new RangeError(`MockClock: not a time: ${String(time)}`);
    return ms;
  }

  now(): number {
    return this.ms;
  }

  /** The current time as an ISO 8601 string (`2026-01-01T00:00:00.000Z`). */
  iso(): string {
    return new Date(this.ms).toISOString();
  }

  /** Moves the clock forward by `ms` milliseconds (never back). */
  advance(ms: number): void {
    if (!Number.isSafeInteger(ms) || ms < 0) throw new RangeError(`MockClock.advance: ${String(ms)} is not a non-negative whole number of milliseconds`);
    this.ms += ms;
  }

  /** Sets the clock to `time` (epoch milliseconds or ISO 8601); it may go back, as a device clock can. */
  set(time: number | string): void {
    this.ms = MockClock.toMs(time);
  }
}
