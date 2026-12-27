# tools/board: the tasks.md parser

`parse.mjs` (Node, no dependency) reads every active change's `openspec/changes/<change>/tasks.md` (not `archive/`) into tasks and resolves their dependencies. It never writes a file. The board sync (bootstrap-foundation 6.3) builds on it. `seed_board.py` is the old one-off seeder.

```sh no-check
node tools/board/parse.mjs                 # "<n> tasks in <m> changes, <e> errors"; errors on stderr as file:line: message; exit 1 on any
node tools/board/parse.mjs --json          # the tasks as JSON
node tools/board/parse.mjs --compare-board --board /path/to/golpo.board.md   # read-only: ticks versus board done state
node --test tools/board/test/parse.test.mjs
```

## The format as found

- `## <group>. <section title>` opens a task section. Any other `## ` heading (for example `## Workflow follow-up`) holds notes, not tasks; plain bullets and prose are ignored.
- `- [ ] <group>.<n> <text> (verify: <v>; model: <haiku|sonnet|opus>; depends: <list>)`; `[x]` or `[X]` is done. The suffix is anchored at the end of the line; `verify` may contain `;`, backticks and parentheses.
- Board id = `<PREFIX>-<group><two-digit n>` (task 7.30 of add-reference-plugins is `REF-730`, 7.15 of bootstrap-foundation is `FND-715`).
- `depends`: `none`, or a comma list of `N.M` (same change), `<change>/N.M` or `<change> N.M` (the last form is used by `add-librivox-debrid 7.3`).
- `prefixes.json` maps each prefix to its change: FND, LIB, PLY, PLG, SRD, REF, TXT, OPN, and DBR (add-librivox-debrid), OSP (open-store-plugins) and ANY (allow-any-host; not NET, whose board ids are whole tickets), which are not in the task text's list of eight.

## Deliberate handling of lines that differ

| Line | Handling |
| --- | --- |
| `(verify, reworded by owner decision ...: ...)` (bootstrap-foundation 3.4) | accepted: `(verify` may be followed by `, <qualifier>` before the colon; the qualifier is dropped |
| a done task with no `depends:` field (add-reference-plugins 7.34, bootstrap-foundation 7.17) | accepted as `none`; an open task without `depends:` is an error |
| text after a `;` in the `depends:` field (`done except the scenario ...`, `owner decision 2026-12-22`) | the list ends at the `;`; the rest is kept as `dependsNote` and is not a dependency |
| `## Workflow follow-up` bullets such as "Needs `add-plugin-runtime` tasks 1.12" | prose, not tasks, not dependencies |

## Errors (each `file:line: message`)

Missing metadata suffix, malformed checkbox line, missing `depends:` on an open task, bad dependency token, unknown dependency, unknown prefix (a change folder or a dependency naming a change that is not in `prefixes.json`), duplicate number, task outside its section, dependency cycle.
