// Steps of features/plugin-management/open-edition-only-packages.feature (complete-book-details D8). The packages are pretend
// apps (tools/release/test/guard-fixture.mjs) with the committed plugins of the repository: the iPhone ones get theirs from the
// real build phase app/ios/release_plugins.sh, the Android ones hold what the Gradle block takes. The check is the real one of
// release builds, tools/release/guard. Real packages are looked at by `make build-check` and `make guard-flavours`.
import { After, Given, Then, When } from '@cucumber/cucumber';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, cpSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readZipBytes } from '../../audit/zip.mjs';
import { DEVELOPMENT_DIR, EDITIONS, pluginFilesFor } from '../../release/first-party-packages.mjs';
import { main } from '../../release/guard/guard.mjs';
import { apkFiles, ipaFiles, zip } from '../../release/test/guard-fixture.mjs';

const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const AUDNEXUS = 'org.golpo.audnexus';
const PLUGINS = { android: 'assets/flutter_assets/assets/plugins', ios: 'Frameworks/App.framework/flutter_assets/assets/plugins' };

After(function () {
  if (this.editionPackages) rmSync(this.editionPackages.dir, { recursive: true, force: true });
});

/** The plugin files that the build phase of the iPhone app leaves in a debug build of `edition`. */
function iphonePlugins(dir, edition) {
  const products = join(dir, `products-${edition}`);
  const plugins = join(products, 'App.framework/flutter_assets/assets/plugins');
  cpSync(join(repo, DEVELOPMENT_DIR), plugins, { recursive: true });
  mkdirSync(join(products, 'bin'));
  writeFileSync(join(products, 'bin/codesign'), '#!/bin/sh\n');
  chmodSync(join(products, 'bin/codesign'), 0o755);
  const env = { PATH: `${join(products, 'bin')}:/usr/bin:/bin`, SRCROOT: join(repo, 'app/ios'), BUILT_PRODUCTS_DIR: products, CONFIGURATION: `Debug-${edition}` };
  const r = spawnSync('/bin/sh', [join(repo, 'app/ios/release_plugins.sh')], { encoding: 'utf8', env });
  assert.equal(r.status, 0, r.stdout + r.stderr);
  return new Map(readdirSync(plugins).map((name) => [name, readFileSync(join(plugins, name))]));
}

function pack(world) {
  const { dir, packages } = world.editionPackages;
  for (const p of packages) {
    const extra = Object.fromEntries([...p.plugins].map(([name, bytes]) => [`${PLUGINS[p.platform]}/${name}`, bytes]));
    p.path = join(dir, `${p.edition}.${p.platform === 'ios' ? 'ipa' : 'apk'}`);
    writeFileSync(p.path, zip((p.platform === 'ios' ? ipaFiles : apkFiles)(p.edition, { extra })));
  }
}

Given('packages of both editions for Android and for iPhone, with the plugins that each edition has', function () {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-edition-packages-'));
  this.editionPackages = { dir, packages: [] };
  for (const edition of EDITIONS) {
    this.editionPackages.packages.push({ edition, platform: 'android', plugins: pluginFilesFor(repo, DEVELOPMENT_DIR, edition) });
    this.editionPackages.packages.push({ edition, platform: 'ios', plugins: iphonePlugins(dir, edition) });
  }
  pack(this);
});

Given('the Audnexus package was put into the store packages', function () {
  const bytes = readFileSync(join(repo, DEVELOPMENT_DIR, `${AUDNEXUS}.golpo`));
  for (const p of this.editionPackages.packages) if (p.edition === 'store') p.plugins.set(`${AUDNEXUS}.golpo`, bytes);
  pack(this);
});

When('the built packages are checked', function () {
  for (const p of this.editionPackages.packages) {
    const lines = [];
    const write = (line) => lines.push(line);
    p.code = main(['--flavour', p.edition, p.path], { out: write, err: write, isolation: false });
    p.text = lines.join('\n');
  }
});

Then('the check passes for every package', function () {
  for (const p of this.editionPackages.packages) assert.equal(p.code, 0, p.text);
});

Then('the open packages hold the Audnexus package and the store packages do not', function () {
  for (const p of this.editionPackages.packages) {
    const names = [...readZipBytes(readFileSync(p.path), { strict: true }).keys()];
    assert.ok(names.some((n) => n.endsWith('/org.golpo.librivox.golpo')), `${p.path}: ${names}`);
    assert.equal(names.some((n) => n.endsWith(`/${AUDNEXUS}.golpo`)), p.edition === 'open', `${p.path}: ${names}`);
  }
});

Then('the check fails for every store package and names Audnexus', function () {
  const stores = this.editionPackages.packages.filter((p) => p.edition === 'store');
  assert.equal(stores.length, 2);
  for (const p of stores) {
    assert.equal(p.code, 1, p.text);
    assert.match(p.text, new RegExp(`LEAK .*holds the plugin ${AUDNEXUS.replaceAll('.', '\\.')}, which only the open edition has`));
  }
});
