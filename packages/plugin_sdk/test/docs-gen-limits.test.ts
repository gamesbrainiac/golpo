import {
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { runDocsGenLimitsCli } from "../src/docs/gen-limits-cli.js";
import {
  TRUST_LEVELS,
  formatValue,
  generateLimitsPage,
  limitAnchor,
  limitsGenerator,
  loadLimitsDocument,
  unitOf,
  valueText,
  noteOf,
} from "../src/docs/gen-limits-page.js";
import { GenError } from "../src/docs/gen-core.js";
import { generateEntryPointsPage } from "../src/docs/gen-entry-points.js";
import { generateHostPage } from "../src/docs/gen-host.js";
import { GROUPS } from "../src/docs/limit-descriptions.js";
import { layoutFor } from "../src/docs/paths.js";
import { checkSamples } from "../src/docs/samples-check.js";
import { buildDocs } from "../src/docs/site.js";

const here = dirname(fileURLToPath(import.meta.url));
const sdkDir = resolve(here, "..");
const repoRoot = resolve(here, "../../..");
const realDocs = join(repoRoot, "docs", "plugins");
const vectorsDir = join(repoRoot, "tools", "plugin-fixtures", "vectors");

// Generation loads the SDK types into a TypeScript program: allow for a loaded machine.
const SLOW = 120_000;
const PAGE = "reference/limits.md";

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), "golpo-docs-gen-limits-"));
});

afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

/** A repository in a temporary folder with copies of the SDK's types and limits and the page's fragments. */
function repo(): {
  docs: string;
  limits: string;
  fragment: (name: string) => string;
} {
  const docs = join(scratch, "docs", "plugins");
  mkdirSync(join(docs, "reference"), { recursive: true });
  const sdk = join(scratch, "packages", "plugin_sdk");
  cpSync(
    join(sdkDir, "src", "docs", "fragments"),
    join(sdk, "src", "docs", "fragments"),
    { recursive: true },
  );
  cpSync(join(sdkDir, "types"), join(sdk, "types"), { recursive: true });
  cpSync(
    join(sdkDir, "policy", "limits.json"),
    join(sdk, "policy", "limits.json"),
  );
  return {
    docs,
    limits: join(sdk, "policy", "limits.json"),
    fragment: (name) => join(sdk, "src", "docs", "fragments", name),
  };
}

function editJson(
  path: string,
  change: (limits: Record<string, Record<string, unknown>>) => void,
): void {
  const parsed = JSON.parse(readFileSync(path, "utf8")) as {
    limits: Record<string, Record<string, unknown>>;
  };
  change(parsed.limits);
  writeFileSync(path, `${JSON.stringify(parsed, null, 2)}\n`);
}

function run(
  args: readonly string[],
  docs: string,
): { code: number; out: string; err: string } {
  let out = "";
  let err = "";
  const code = runDocsGenLimitsCli(
    args,
    { docs },
    (t) => (out += t),
    (t) => (err += t),
  );
  return { code, out, err };
}

const realLimits = (): Record<string, Record<string, unknown>> =>
  (
    JSON.parse(readFileSync(join(sdkDir, "policy", "limits.json"), "utf8")) as {
      limits: Record<string, Record<string, unknown>>;
    }
  ).limits;

const committed = (): string => readFileSync(join(realDocs, PAGE), "utf8");

describe("unit rendering", () => {
  it("shows sizes in the largest binary unit that divides them, with the exact bytes", () => {
    expect(formatValue(2097152, "bytes")).toBe("2 MiB (2097152 bytes)");
    expect(formatValue(524288, "bytes")).toBe("512 KiB (524288 bytes)");
    expect(formatValue(1048576, "bytes")).toBe("1 MiB (1048576 bytes)");
    expect(formatValue(68719476736, "bytes")).toBe(
      "64 GiB (68719476736 bytes)",
    );
    expect(formatValue(5308416, "bytes")).toBe("5184 KiB (5308416 bytes)");
    expect(formatValue(64, "bytes")).toBe("64 bytes");
    expect(formatValue(1, "bytes")).toBe("1 byte");
    expect(formatValue(1000, "bytes")).toBe("1000 bytes");
  });

  it("shows durations in the largest unit that divides them, with the exact value", () => {
    expect(formatValue(2000, "milliseconds")).toBe("2 seconds (2000 ms)");
    expect(formatValue(1000, "milliseconds")).toBe("1 second (1000 ms)");
    expect(formatValue(250, "milliseconds")).toBe("250 ms");
    expect(formatValue(2750, "milliseconds")).toBe("2750 ms");
    expect(formatValue(120000, "milliseconds")).toBe("2 minutes (120000 ms)");
    expect(formatValue(900000, "milliseconds")).toBe("15 minutes (900000 ms)");
    expect(formatValue(3600000, "milliseconds")).toBe("1 hour (3600000 ms)");
    expect(formatValue(34560000000, "milliseconds")).toBe(
      "400 days (34560000000 ms)",
    );
    expect(formatValue(60, "seconds")).toBe("1 minute (60 seconds)");
    expect(formatValue(3600, "seconds")).toBe("1 hour (3600 seconds)");
    expect(formatValue(1, "seconds")).toBe("1 second");
    expect(formatValue(31536000, "seconds")).toBe(
      "365 days (31536000 seconds)",
    );
    expect(formatValue(1099511627776, "seconds")).toBe("1099511627776 seconds");
  });

  it("shows characters, digits and plain counts", () => {
    expect(formatValue(256, "characters")).toBe("256 characters");
    expect(formatValue(1, "characters")).toBe("1 character");
    expect(formatValue(12, "digits")).toBe("12 digits");
    expect(formatValue(64, "count")).toBe("64");
    expect(formatValue(9007199254740991, "count")).toBe("9007199254740991");
  });

  it("takes the unit from the name unless the description says otherwise", () => {
    expect(unitOf("maxIconBytes", "x")).toBe("bytes");
    expect(unitOf("fetchDeadlineMs", "x")).toBe("milliseconds");
    expect(unitOf("maxDurationSeconds", "x")).toBe("seconds");
    expect(unitOf("maxStorageKeyChars", "x")).toBe("characters");
    expect(unitOf("idMaxLength", "x")).toBe("characters");
    expect(unitOf("maxSettings", "x")).toBe("count");
    expect(unitOf("maxRotationChainLength", ["count", "x"])).toBe("count");
  });
});

describe("the limits of the page", () => {
  it("describes every limit of policy/limits.json and nothing else", () => {
    const document = loadLimitsDocument(layoutFor(realDocs));
    const file = realLimits();
    expect(document.groups.map((group) => group.key)).toEqual(
      Object.keys(file),
    );
    expect(Object.keys(GROUPS)).toEqual(Object.keys(file));
    for (const [group, limits] of Object.entries(file)) {
      expect(Object.keys(GROUPS[group]?.limits ?? {}).sort()).toEqual(
        Object.keys(limits).sort(),
      );
    }
    expect(document.rows.length).toBe(
      Object.values(file).reduce(
        (sum, limits) => sum + Object.keys(limits).length,
        0,
      ),
    );
    for (const row of document.rows) {
      expect(row.description.length).toBeGreaterThan(10);
      expect(row.description).toMatch(/[.]$/);
    }
  });

  it("renders every limit with its value, unit and description, and its group when two groups share the name", () => {
    const text = committed();
    const file = realLimits();
    const counts = new Map<string, number>();
    for (const limits of Object.values(file))
      for (const name of Object.keys(limits))
        counts.set(name, (counts.get(name) ?? 0) + 1);
    for (const [group, limits] of Object.entries(file)) {
      for (const [name, value] of Object.entries(limits)) {
        const shared = (counts.get(name) ?? 0) > 1;
        const heading = `\n#### \`${name}\`${shared ? ` (${group})` : ""}\n\nValue: `;
        const at = text.indexOf(heading);
        expect(at, `${group}.${name} has no section`).toBeGreaterThan(-1);
        const line = text.slice(
          at + heading.length,
          text.indexOf("\n", at + heading.length),
        );
        if (typeof value === "number") {
          expect(line, `${group}.${name}`).toContain(String(value));
        } else {
          for (const [entryPoint, ms] of Object.entries(
            value as Record<string, number>,
          )) {
            expect(line).toContain(`\`${entryPoint}\``);
            expect(line).toContain(String(ms));
          }
        }
        expect(line.length).toBeGreaterThan(String(value).length + 10);
      }
    }
  });

  it("tells the limits that two groups share apart, in the heading and the anchor", () => {
    const text = committed();
    for (const name of [
      "idMaxLength",
      "descriptionMaxLength",
      "maxSafeInteger",
    ]) {
      expect(text).toContain(`\n#### \`${name}\` (manifest)\n`);
      expect(text).toContain(`\n#### \`${name}\` (contracts)\n`);
      expect(limitAnchor(name, "manifest")).not.toBe(
        limitAnchor(name, "contracts"),
      );
    }
    expect(limitAnchor("idMaxLength", "manifest")).toBe("idmaxlength-manifest");
    expect(limitAnchor("maxPluginValueBytes")).toBe("maxpluginvaluebytes");
    expect(text).toContain("Value: 100 characters. Longest plugin `id`.");
    expect(text).toContain(
      "Value: 256 characters. Longest id of an item or a book.",
    );
  });

  it("gives the value of the call deadlines by entry point", () => {
    const row = loadLimitsDocument(layoutFor(realDocs)).rows.find(
      (item) => item.name === "pluginCallDeadlinesMs",
    );
    expect(row).toBeDefined();
    expect(valueText(row as NonNullable<typeof row>)).toBe(
      "`acquire` 2 minutes (120000 ms), `getDownload` 2 minutes (120000 ms), `signIn` 2 minutes (120000 ms)",
    );
  });

  it("links a limit named in a description to its section and checks the name", () => {
    expect(committed()).toContain(
      "(see [`pluginCallDeadlinesMs`](#plugincalldeadlinesms))",
    );
  });
});

describe("the generator", () => {
  it(
    "writes the same page every time, with no date and no path of the machine",
    () => {
      const { docs } = repo();
      const layout = layoutFor(docs);
      const first = generateLimitsPage(layout);
      expect(generateLimitsPage(layout)).toBe(first);
      expect(first).not.toContain(scratch);
      expect(first).not.toContain(repoRoot);
      expect(first).not.toMatch(/\b20\d\d-\d\d-\d\d/);
      expect(
        first.startsWith(
          '---\ntitle: Limits, permissions and trust levels\ntargets: "1.2"\n---\n',
        ),
      ).toBe(true);
      expect(limitsGenerator.script).toBe("docs:gen:limits");
      expect(limitsGenerator.page).toBe(PAGE);
    },
    SLOW,
  );

  it(
    "writes the page, passes --check, fails after a hand edit, and passes again after regeneration",
    () => {
      const { docs } = repo();
      expect(run(["--check"], docs).code).toBe(1);
      expect(run([`--docs=${docs}`], docs).code).toBe(0);
      expect(run(["--check"], docs).code).toBe(0);
      const file = join(docs, PAGE);
      writeFileSync(
        file,
        readFileSync(file, "utf8").replace("Value: 32.", "Value: 33."),
      );
      const failed = run(["--check"], docs);
      expect(failed.code).toBe(1);
      expect(failed.err).toContain("out of date");
      expect(failed.err).toContain("npm run docs:gen:limits");
      expect(run([], docs).code).toBe(0);
      expect(run(["--check"], docs).code).toBe(0);
    },
    SLOW,
  );

  it(
    "fails --check after a value changes in limits.json, and the new page has the new value",
    () => {
      const { docs, limits } = repo();
      expect(run([], docs).code).toBe(0);
      editJson(limits, (all) => {
        (all["watchdog"] as Record<string, unknown>)["pluginCpuBudgetMs"] =
          2750;
        (all["sandbox"] as Record<string, unknown>)["maxPluginValueBytes"] =
          3 * 1024 * 1024;
      });
      expect(run(["--check"], docs).code).toBe(1);
      expect(run([], docs).code).toBe(0);
      const text = readFileSync(join(docs, PAGE), "utf8");
      expect(text).toContain("Value: 2750 ms.");
      expect(text).toContain("Value: 3 MiB (3145728 bytes).");
      expect(run(["--check"], docs).code).toBe(0);
    },
    SLOW,
  );

  it(
    "stops for a limit without a description, naming it",
    () => {
      const { docs, limits } = repo();
      editJson(limits, (all) => {
        (all["storage"] as Record<string, unknown>)["maxStorageNewLimit"] = 7;
      });
      const result = run([], docs);
      expect(result.code).toBe(1);
      expect(result.err).toContain(
        "storage.maxStorageNewLimit has no description",
      );
      expect(existsSync(join(docs, PAGE))).toBe(false);
    },
    SLOW,
  );

  it(
    "stops for a description of a limit the file lacks, and for a group without a section",
    () => {
      const { docs, limits } = repo();
      editJson(limits, (all) => {
        delete (all["storage"] as Record<string, unknown>)["maxStorageEntries"];
        all["newArea"] = { newAreaMaxBytes: 5 };
      });
      const result = run([], docs);
      expect(result.code).toBe(1);
      expect(result.err).toContain(
        "describes storage.maxStorageEntries, which policy/limits.json lacks",
      );
      expect(result.err).toContain(
        'group "newArea" of policy/limits.json has no section',
      );
    },
    SLOW,
  );

  it(
    "stops for a value that is not a non-negative integer",
    () => {
      const { docs, limits } = repo();
      editJson(limits, (all) => {
        (all["storage"] as Record<string, unknown>)["maxStorageEntries"] =
          "many";
      });
      const result = run([], docs);
      expect(result.code).toBe(1);
      expect(result.err).toContain(
        "storage.maxStorageEntries is not a non-negative integer",
      );
    },
    SLOW,
  );

  it(
    "stops when the consent fragment lacks a capability",
    () => {
      const { docs, fragment } = repo();
      const file = fragment("consent-text.md");
      writeFileSync(
        file,
        readFileSync(file, "utf8").replace("| `texts` |", "| `textz` |"),
      );
      const result = run([], docs);
      expect(result.code).toBe(1);
      expect(result.err).toContain("has no row for the capability texts");
    },
    SLOW,
  );

  it(
    "stops when the trust fragment is missing",
    () => {
      const { docs, fragment } = repo();
      rmSync(fragment("trust-levels.md"));
      expect(() => generateLimitsPage(layoutFor(docs))).toThrow(GenError);
    },
    SLOW,
  );

  it("rejects an unknown argument", () => {
    const { docs } = repo();
    expect(run(["--nope"], docs).code).toBe(2);
  });
});

describe("permissions", () => {
  const entryRows = (): string[][] => {
    const text = committed();
    const start = text.indexOf("Entries the host accepts and refuses:");
    const end = text.indexOf("How an allowlist matches a host:");
    return text
      .slice(start, end)
      .split("\n")
      .filter((line) => line.startsWith("| `"))
      .map((line) =>
        line
          .split(" | ")
          .map((part) => part.replace(/^\| /, "").replace(/ \|$/, "")),
      );
  };

  it("draws its allowlist examples from the shared vectors", () => {
    const vectors = JSON.parse(
      readFileSync(join(vectorsDir, "allowlist.json"), "utf8"),
    ) as {
      patternCases: {
        pattern: string;
        description: string;
        expected: { ok: boolean; canonical?: string };
      }[];
    };
    const rows = entryRows();
    expect(rows.length).toBeGreaterThanOrEqual(15);
    let accepted = 0;
    let refused = 0;
    for (const [entry, result, why] of rows) {
      const pattern = (entry ?? "").slice(1, -1);
      const found = vectors.patternCases.find(
        (item) => item.pattern === pattern,
      );
      expect(found, `no vector case for ${pattern}`).toBeDefined();
      expect(why).toBe(found?.description);
      if (found?.expected.ok === true) {
        accepted++;
        expect(result).toBe(`accepted as \`${found.expected.canonical}\``);
      } else {
        refused++;
        expect(result).toMatch(/^refused: /);
      }
    }
    expect(accepted).toBeGreaterThanOrEqual(5);
    expect(refused).toBeGreaterThanOrEqual(10);
  });

  it("draws its sign-in examples from the manifest vectors", () => {
    const vectors = JSON.parse(
      readFileSync(join(vectorsDir, "manifest.json"), "utf8"),
    ) as {
      cases: {
        name: string;
        description: string;
        expected: { ok: boolean; code?: string; field?: string };
      }[];
    };
    const text = committed();
    const section = text.slice(
      text.indexOf("### Sign-in domains"),
      text.indexOf("### Rules between fields"),
    );
    const rows = section
      .split("\n")
      .filter(
        (line) =>
          line.startsWith("| ") &&
          !line.startsWith("| Case") &&
          !line.startsWith("| ---"),
      );
    expect(rows.length).toBeGreaterThanOrEqual(8);
    for (const row of rows) {
      const [description, result] = row
        .replace(/^\| /, "")
        .replace(/ \|$/, "")
        .split(" | ");
      const found = vectors.cases.find((item) => noteOf(item) === description);
      expect(found, `no vector case described "${description}"`).toBeDefined();
      expect(result).toBe(
        found?.expected.ok === true
          ? "accepted"
          : `refused: \`${found?.expected.code}\` at \`${found?.expected.field}\``,
      );
    }
  });

  it("names the same capabilities as the entry-point reference", () => {
    const text = committed();
    const entryPoints = readFileSync(
      join(realDocs, "reference", "entry-points.md"),
      "utf8",
    );
    const section = entryPoints.slice(
      entryPoints.indexOf("| Capability |"),
      entryPoints.indexOf("## Errors"),
    );
    const names = [...section.matchAll(/^\| `([\w-]+)` \|/gm)].map(
      (match) => match[1] ?? "",
    );
    expect(names.length).toBe(6);
    expect(text).toContain(
      `declares at least one capability: ${names.map((name) => `\`${name}\``).join(", ")}.`,
    );
    expect(text).toContain("(entry-points.md#capabilities)");
  });

  it("says what it leaves to the manifest reference", () => {
    expect(committed()).toContain("### What this page does not generate");
    expect(committed()).toContain("[manifest reference](manifest.md)");
  });
});

describe("trust levels", () => {
  const kebab = (name: string): string =>
    name.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`);
  const dart = (path: string): string | undefined => {
    const file = join(
      repoRoot,
      "packages",
      "golpo_plugin_host",
      "lib",
      "src",
      path,
    );
    return existsSync(file) ? readFileSync(file, "utf8") : undefined;
  };

  it("names two levels, as the app's code does", () => {
    expect(TRUST_LEVELS).toEqual(["first-party", "unverified"]);
    const keys = dart("install/publisher_keys.dart");
    if (keys === undefined) return;
    const body = /enum TrustLevel \{([\s\S]*?)\n\}/.exec(keys)?.[1] ?? "";
    const names = [...body.matchAll(/^\s*(\w+),/gm)].map((match) =>
      kebab(match[1] ?? ""),
    );
    expect(names).toEqual([...TRUST_LEVELS]);
    const installed = dart("install/installed_plugins.dart") ?? "";
    expect(installed).toContain(
      `CHECK (trust IN (${TRUST_LEVELS.map((level) => `'${level}'`).join(", ")}))`,
    );
    const store = dart("trust/trust_store.dart") ?? "";
    expect(store).toContain(
      `CHECK (trust IN (${TRUST_LEVELS.map((level) => `'${level}'`).join(", ")}))`,
    );
  });

  it("maps every signature outcome of the package vectors to a level, and says so on the page", () => {
    const vectors = JSON.parse(
      readFileSync(join(vectorsDir, "package.json"), "utf8"),
    ) as { cases: { expected: { ok: boolean; trust?: string } }[] };
    const outcomes = new Set(
      vectors.cases.flatMap((item) =>
        item.expected.ok && item.expected.trust !== undefined
          ? [item.expected.trust]
          : [],
      ),
    );
    expect([...outcomes].sort()).toEqual([
      "first-party",
      "publisher-signed-pinned",
      "publisher-signed-unknown",
      "unsigned",
    ]);
    const text = committed();
    const section = text.slice(text.indexOf("## Trust levels"));
    expect(section).toContain(
      "exactly two trust levels: `first-party` and `unverified`",
    );
    const rows = section
      .split("\n")
      .filter((line) => /\| `(first-party|unverified)` \|/.test(line));
    expect(rows.length).toBe(outcomes.size);
    expect(rows.filter((row) => row.includes("`first-party`")).length).toBe(1);
  });

  it("quotes only texts that the app or the specification write", () => {
    const sources = [
      "app/lib/features/plugins/detail/plugin_detail_text.dart",
      "app/lib/features/plugins/list/plugin_list_text.dart",
      "app/lib/features/plugins/sign_in/sign_in_warning_sheet.dart",
      "openspec/changes/add-plugin-runtime/specs/plugin-management/spec.md",
      "packages/golpo_plugin_host/doc/host-api-v1.md",
    ].map((path) => join(repoRoot, path));
    if (!sources.every((file) => existsSync(file))) return;
    const corpus = sources
      .map((file) => readFileSync(file, "utf8"))
      .join("\n")
      .replace(/\\'/g, "'")
      .replace(/\s+/g, " ")
      .replace(/["'] ["']/g, "");
    let checked = 0;
    for (const name of ["trust-levels.md", "consent-text.md"]) {
      const text = readFileSync(
        join(sdkDir, "src", "docs", "fragments", name),
        "utf8",
      );
      for (const match of text.matchAll(/"([^"]+)"/g)) {
        const quoted = (match[1] ?? "").replace(/\.$/, "");
        // A quoted text is a whole text of the app, or a start of one that carries a name after it.
        expect(
          corpus,
          `"${quoted}" is not a text of the app or the specification`,
        ).toContain(quoted);
        checked++;
      }
    }
    expect(checked).toBeGreaterThan(20);
  });
});

describe("the committed pages", () => {
  it(
    "has a committed page that equals a fresh generation",
    () => {
      expect(generateLimitsPage(layoutFor(realDocs))).toBe(committed());
      expect(run(["--check"], realDocs).code).toBe(0);
    },
    SLOW,
  );

  it(
    "leaves the other generated pages current",
    () => {
      const layout = layoutFor(realDocs);
      expect(generateHostPage(layout)).toBe(
        readFileSync(join(realDocs, "reference", "host-api.md"), "utf8"),
      );
      expect(generateEntryPointsPage(layout)).toBe(
        readFileSync(join(realDocs, "reference", "entry-points.md"), "utf8"),
      );
    },
    SLOW,
  );

  it("links only to anchors that exist", () => {
    const text = committed();
    const ids = new Set(
      [...text.matchAll(/^#{1,6} (.+)$/gm)].map((m) =>
        (m[1] ?? "")
          .toLowerCase()
          .replace(/[^\p{L}\p{N}\s-]/gu, "")
          .trim()
          .replace(/\s+/g, "-"),
      ),
    );
    const links = [...text.matchAll(/\]\(#([^)]+)\)/g)].map((m) => m[1] ?? "");
    expect(links.length).toBeGreaterThan(30);
    expect(links.filter((id) => !ids.has(id))).toEqual([]);
    const headings = [...text.matchAll(/^#{1,6} (.+)$/gm)].map((m) => m[1]);
    expect(new Set(headings).size).toBe(headings.length);
  });

  it(
    "passes the docs build and the sample checker",
    async () => {
      const built = buildDocs({
        docsDir: realDocs,
        outDir: join(scratch, "out"),
      });
      expect(built.diagnostics).toEqual([]);
      expect(built.ok).toBe(true);
      const html = readFileSync(
        join(scratch, "out", "reference", "limits.html"),
        "utf8",
      );
      expect(html).toContain('<h4 id="maxpluginvaluebytes">');
      expect(html).toContain('<h4 id="idmaxlength-manifest">');
      const samples = await checkSamples({
        docsDir: realDocs,
        pages: ["reference/limits"],
        verbose: false,
      });
      expect(samples.problems).toEqual([]);
    },
    SLOW,
  );

  it("is linked from the docs README", () => {
    expect(readFileSync(join(realDocs, "README.md"), "utf8")).toContain(
      "](reference/limits.md)",
    );
  });
});
