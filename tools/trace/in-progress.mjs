/**
 * Parse tools/trace/in-progress.txt: one `<change>:<capability>` per line,
 * `#` comments and blank lines allowed. Returns [{change, capability, line}].
 * Throws an Error naming the line number on a malformed line.
 */
export function parseInProgress(text, path = 'in-progress.txt') {
  const out = [];
  text.split(/\r?\n/).forEach((raw, i) => {
    const line = raw.replace(/#.*$/, '').trim();
    if (!line) return;
    const m = line.match(/^([a-z0-9][a-z0-9-]*):([a-z0-9][a-z0-9-]*)$/);
    if (!m) throw new Error(`${path}:${i + 1}: expected "<change>:<capability>", got "${raw.trim()}"`);
    out.push({ change: m[1], capability: m[2], line: i + 1 });
  });
  return out;
}
