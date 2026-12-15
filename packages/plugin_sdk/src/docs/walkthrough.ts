// The commands of the search plugin walkthrough (`WALKTHROUGH.md`). The walkthrough runner (`npm run test:walkthrough`)
// and the docs checks read the commands from the document, so the document is the only copy of them.
//
// A command is a line of a fenced block whose info string is exactly `sh`. Blank lines and lines that start with `#`
// are not commands. A line that ends with a backslash is refused: each command is one line.

export interface WalkthroughCommand {
  /** The 1-based line of the command in the Markdown file. */
  readonly line: number;
  readonly text: string;
}

export function extractWalkthroughCommands(markdown: string): WalkthroughCommand[] {
  const commands: WalkthroughCommand[] = [];
  let open: { readonly marker: string; readonly shell: boolean } | undefined;
  markdown.split('\n').forEach((raw, index) => {
    const fence = /^\s*(`{3,}|~{3,})(.*)$/.exec(raw);
    if (open === undefined) {
      if (fence !== null) open = { marker: fence[1] ?? '', shell: (fence[2] ?? '').trim() === 'sh' };
      return;
    }
    const closing = raw.trim();
    if (/^(`{3,}|~{3,})$/.test(closing) && closing.startsWith(open.marker[0] ?? '') && closing.length >= open.marker.length) {
      open = undefined;
      return;
    }
    if (!open.shell) return;
    const text = raw.trim();
    if (text === '' || text.startsWith('#')) return;
    if (text.endsWith('\\')) throw new Error(`WALKTHROUGH.md:${index + 1}: a command must fit on one line (no trailing backslash)`);
    commands.push({ line: index + 1, text });
  });
  return commands;
}
