# tools/test

cucumber-js suite for the `@tooling` capabilities. It runs the top-level
`features/**/*.feature` files tagged `@tooling`, shelling out to the real
commands against throwaway fixture repositories.

    npm --prefix tools ci
    npm --prefix tools test                       # all @tooling scenarios
    npm --prefix tools test -- --name "Missing feature scenario"   # one scenario

Extra arguments after `--` go to cucumber-js. Config: `tools/cucumber.cjs`.

## Layout

- `support/world.js`: the World and fixture helpers.
- `steps/*.steps.js`: step definitions. Reuse parameterised steps; cucumber fails on ambiguous ones.

## World helpers (`this` inside a step)

- `createFixtureRepo()`: temp dir with `git init`; deleted after each scenario.
- `writeFile(rel, content)`, `writeSpec(capability, content, {change})`,
  `writeFeature(capability, name, content)`, `writeInProgress(lines)`.
- `run(command, args, {env})`: runs in the repo; sets `this.result = {code, stdout, stderr}`.
- `assertExitCode(n)`, `assertFailed()`, `assertOutputContains(s)`, `assertOutputLacks(s)`.

A pending step is `() => 'pending'`. Replace it with a real body to implement it.

## Unit suites

`npm --prefix tools test` goes through `test/run.mjs`. A first argument naming a
unit suite runs it with `node --test`; anything else is passed to cucumber-js.

    npm --prefix tools test -- trace-parse   # tools/trace/test/*.test.mjs
    npm --prefix tools run test:unit         # every tools/*/test/*.test.mjs
