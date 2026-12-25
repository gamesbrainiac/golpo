// The author-facing types of @golpoaudio/plugin-sdk. Importing the package also brings in the global `host`
// (see host.d.ts) and `definePlugin` (entry-points.d.ts, run-time half in src/plugin/define-plugin.ts).
export * from './host.js';
export * from './contracts.js';
export * from './entry-points.js';
