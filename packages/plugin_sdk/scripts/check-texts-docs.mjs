// `npm run check:texts-docs`: fails when an exported `texts` symbol of the public types has no doc comment.
// The symbols are every exported declaration named `Text*` in types/*.d.ts with each of its members, the entry points
// `searchTexts` and `getTextDownload`. Run `npm run typecheck` for the types themselves.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import ts from 'typescript';

const typesDir = join(dirname(fileURLToPath(import.meta.url)), '..', 'types');
const ENTRY_POINTS = new Set(['searchTexts', 'getTextDownload']);
const missing = [];
let checked = 0;

const documented = (node) => ts.getJSDocCommentsAndTags(node).some((d) => ts.isJSDoc(d) && String(d.comment ?? '').trim() !== '');
const nameOf = (node) => (node.name && ts.isIdentifier(node.name) ? node.name.text : node.name && ts.isStringLiteral(node.name) ? node.name.text : undefined);

function require(file, label, node) {
  checked++;
  if (!documented(node)) missing.push(`${file}: ${label}`);
}

for (const file of ['contracts.d.ts', 'entry-points.d.ts', 'host.d.ts', 'index.d.ts']) {
  const source = ts.createSourceFile(file, readFileSync(join(typesDir, file), 'utf8'), ts.ScriptTarget.Latest, true);
  for (const statement of source.statements) {
    const name = nameOf(statement);
    const exported = statement.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword) ?? false;
    if (exported && name !== undefined && name.startsWith('Text')) {
      require(file, name, statement);
      if (ts.isInterfaceDeclaration(statement)) for (const m of statement.members) require(file, `${name}.${nameOf(m) ?? '?'}`, m);
    }
    if (ts.isInterfaceDeclaration(statement) && name === 'EntryPoints') {
      for (const m of statement.members) {
        const member = nameOf(m);
        if (ENTRY_POINTS.has(member)) require(file, `${name}.${member}`, m);
      }
    }
  }
}

if (missing.length > 0) {
  console.error(`check:texts-docs: ${missing.length} undocumented texts symbol(s):\n${missing.map((m) => `  ${m}`).join('\n')}`);
  process.exit(1);
}
console.log(`check:texts-docs: ${checked} texts symbols, all documented.`);
