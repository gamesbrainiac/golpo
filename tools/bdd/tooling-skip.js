// Cucumber support file for the tooling suite: scenarios that the tag rules defer
// (tools/bdd/tags.mjs) are skipped before any step runs. make bdd relabels them.
import { Before } from '@cucumber/cucumber';
import { classify, fromStrings, inContainer } from './tags.mjs';

Before(function ({ pickle }) {
  const { kind } = classify(fromStrings(pickle.tags.map((t) => t.name)), { container: inContainer() });
  if (kind !== 'run') return 'skipped';
  return undefined;
});
