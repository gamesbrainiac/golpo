// The Android manifests of the app SOURCES as the tree the artefact guard's isolation check reads (the same shape
// parseXmlTree of tools/release/guard/isolation.mjs makes from `aapt2 dump xmltree`), for one edition: the manifest
// placeholders are replaced the way Gradle does it (${applicationId}, ${golpoCallbackScheme}), elements marked
// tools:node="remove" are dropped, and the tools: namespace is not an attribute of the app.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

/** The XML of one manifest as { tag, attrs: Map, children }. A small reader for the tame manifests of this app. */
export function parseManifestXml(xml) {
  const text = xml.replace(/<!--[\s\S]*?-->/g, '');
  const root = { tag: '#root', attrs: new Map(), children: [] };
  const stack = [root];
  for (const m of text.matchAll(/<(\/?)([\w.-]+)((?:\s+[\w:.-]+\s*=\s*"[^"]*")*)\s*(\/?)>/g)) {
    const [, closing, tag, attrText, selfClosing] = m;
    if (closing) {
      stack.pop();
      continue;
    }
    const attrs = new Map();
    for (const a of attrText.matchAll(/([\w:.-]+)\s*=\s*"([^"]*)"/g)) attrs.set(a[1], a[2]);
    const node = { tag, attrs, children: [] };
    stack[stack.length - 1].children.push(node);
    if (!selfClosing) stack.push(node);
  }
  return root.children.find((c) => c.tag === 'manifest');
}

/** The manifest as one edition's build merges it: placeholders filled, tools: attributes and removed elements gone. */
export function editionManifest(xml, { applicationId, callbackScheme }) {
  const fill = (v) => v.replaceAll('${applicationId}', applicationId).replaceAll('${golpoCallbackScheme}', callbackScheme);
  const clean = (node) => ({
    tag: node.tag,
    attrs: new Map([...node.attrs]
      .filter(([k]) => !k.startsWith('tools:') && !k.startsWith('xmlns'))
      .map(([k, v]) => [k.replace(/^android:/, ''), fill(v)])),
    children: node.children.filter((c) => c.attrs.get('tools:node') !== 'remove').map(clean),
  });
  return clean(parseManifestXml(xml));
}

/** The callback scheme each edition's Gradle build passes, read from app/android/app/build.gradle.kts. */
export function callbackSchemes(root) {
  const gradle = readFileSync(join(root, 'app/android/app/build.gradle.kts'), 'utf8');
  const m = /golpoCallbackScheme: String =\s*if \(dartDefines\["GOLPO_FLAVOUR"\] == "store"\) "([^"]+)" else "([^"]+)"/.exec(gradle);
  if (!m) throw new Error('the callback scheme rule is not in build.gradle.kts');
  return { store: m[1], open: m[2] };
}

/** The source manifests a debug build of an edition merges, as trees. */
export function sourceManifests(root, edition, ids) {
  const schemes = callbackSchemes(root);
  return ['main', 'debug'].map((set) => editionManifest(
    readFileSync(join(root, `app/android/app/src/${set}/AndroidManifest.xml`), 'utf8'),
    { applicationId: ids[edition], callbackScheme: schemes[edition] },
  ));
}
