import { Given, When, Then } from "@cucumber/cucumber";
import {
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";
import assert from "node:assert/strict";
import { runCli, sdk } from "../support/sdk.js";

// Steps of the unpacked @plugin-sdk scenarios (task REF-118; features/plugin-sdk/unpacked.feature).
// Contract assumed from the plugin-sdk spec ("Unpacked output") and tasks 1.19: `golpo-plugin pack
// --unpacked [--sign --key <file>] --out <dir>` writes manifest.json, the bundle and, when signing,
// `signature` into <dir>, byte-equal to what the packed `.golpo` holds; `golpo-plugin verify <dir>`
// accepts such a directory. Until REF-119 the flag does not exist, so every step that runs it fails
// on the command, which is why the scenarios are deferred (@wip @REF-119; REF-121 removes the tags).
// Not asserted here: that the Dart installer accepts the directory (REF-120, sdk-interop CI job).

const dir = (world, name) => join(world.repoDir, name);

function readManifestIn(world, name) {
  return JSON.parse(
    readFileSync(join(dir(world, name), "manifest.json"), "utf8"),
  );
}

/** The files of a .golpo archive, by name, read with the system unzip. */
function archiveFiles(world, packageName) {
  const pkg = dir(world, packageName);
  const work = mkdtempSync(join(tmpdir(), "golpo-unpacked-"));
  try {
    const r = spawnSync("unzip", ["-q", pkg, "-d", work], { encoding: "utf8" });
    assert.equal(r.status, 0, `unzip failed: ${r.stderr}`);
    return Object.fromEntries(
      readdirSync(work).map((n) => [n, readFileSync(join(work, n))]),
    );
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

function assertSameFiles(world, name, expected, what) {
  const actual = readdirSync(dir(world, name)).sort();
  assert.deepEqual(
    actual,
    Object.keys(expected).sort(),
    `files in ${name} differ from ${what}`,
  );
  for (const [file, bytes] of Object.entries(expected)) {
    assert.ok(
      readFileSync(join(dir(world, name), file)).equals(bytes),
      `${name}/${file} differs from the file in ${what}`,
    );
  }
}

Given("an unpacked output {string}", function (out) {
  runCli(this, "golpo-plugin build");
  this.assertExitCode(0);
  runCli(this, `golpo-plugin pack --unpacked --out ${out}`);
  this.assertExitCode(0);
});

When(
  "one byte of the bundle in the directory {string} is changed",
  function (name) {
    const file = join(dir(this, name), readManifestIn(this, name).bundle.file);
    const bytes = readFileSync(file);
    bytes[bytes.length - 1] ^= 0x01;
    writeFileSync(file, bytes);
  },
);

When(
  "the manifest in {string} is rewritten with different whitespace",
  function (name) {
    const file = join(dir(this, name), "manifest.json");
    writeFileSync(
      file,
      JSON.stringify(readManifestIn(this, name), null, "\t") + "\n\n",
    );
  },
);

When("a field of the manifest in {string} is changed", function (name) {
  const manifest = readManifestIn(this, name);
  manifest.name = `${manifest.name} (edited)`;
  writeFileSync(
    join(dir(this, name), "manifest.json"),
    JSON.stringify(manifest, null, 2) + "\n",
  );
});

Then(
  "the directory {string} holds exactly the files {string}",
  function (name, list) {
    const expected = list
      .split(",")
      .map((s) => s.trim())
      .sort();
    assert.deepEqual(readdirSync(dir(this, name)).sort(), expected);
  },
);

Then(
  "the manifest in {string} carries the sha256 of the bundle beside it",
  function (name) {
    const manifest = readManifestIn(this, name);
    const bytes = readFileSync(join(dir(this, name), manifest.bundle.file));
    const r = spawnSync("shasum", ["-a", "256"], {
      input: bytes,
      encoding: "utf8",
    });
    assert.equal(manifest.bundle.sha256, r.stdout.split(" ")[0]);
  },
);

Then(
  "the files in {string} equal those of a package packed from the project",
  function (name) {
    runCli(this, "golpo-plugin pack --out plugin.golpo");
    this.assertExitCode(0);
    assertSameFiles(
      this,
      name,
      archiveFiles(this, "plugin.golpo"),
      "plugin.golpo",
    );
  },
);

Then(
  "the files in {string} equal those of a package signed with {string}",
  function (name, key) {
    sdk(this);
    runCli(this, "golpo-plugin pack --out plugin.golpo");
    this.assertExitCode(0);
    runCli(this, `golpo-plugin sign plugin.golpo --key ${key}`);
    this.assertExitCode(0);
    assertSameFiles(
      this,
      name,
      archiveFiles(this, "plugin.golpo"),
      "the signed plugin.golpo",
    );
  },
);
