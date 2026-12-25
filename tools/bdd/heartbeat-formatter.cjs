// Cucumber formatter for the tooling suite of tools/bdd/run.mjs (FND-717): one short line on stdout
// about every 30 s while scenarios finish, so the gate log (and CI's no-output limit) sees progress.
// The results themselves come from the message formatter; run.mjs prints them.
const { Formatter } = require('@cucumber/cucumber');

const EVERY_MS = 30_000;

module.exports = class HeartbeatFormatter extends Formatter {
  constructor(options) {
    super(options);
    const started = Date.now();
    let last = started;
    let finished = 0;
    options.eventBroadcaster.on('envelope', (envelope) => {
      if (!envelope.testCaseFinished || envelope.testCaseFinished.willBeRetried) return;
      finished++;
      const now = Date.now();
      if (now - last < EVERY_MS) return;
      last = now;
      const s = Math.floor((now - started) / 1000);
      const clock = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
      this.log(`bdd tooling: ${clock} ${finished} scenarios finished\n`);
    });
  }
};
